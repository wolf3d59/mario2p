; Install the co-op patch and restart through the BIOS reset vector.
; Entry at $0301. Control never returns to the trampoline.
;
; The trampoline reads controller 1 once per frame and jumps here.
; See https://github.com/threecreepio/smb1j-ace-tc
; Read two bytes per frame, controller 1 first. A record can start
; on either controller. Its layout is
;     address low, address high, count, data (count 0 means 256 bytes)
; A zero high byte ends the stream before the count is read.
;
; Build: ca65 src/loader.s -o build/loader.o
;        ld65 -C src/loader.cfg build/loader.o -o dist/loader.bin

FDSBIOS_VINTWAIT   = $E1B2      ; BIOS: wait for the next NMI
FDSBIOS_READPADS   = $E9EB      ; BIOS: read both pads into $F5 and $F6
READPADS_CTL1      = $F5
READPADS_CTL2      = $F6
PPU_CTRL_REG1      = $2000
PPU_CTRL_REG2      = $2001
PPU_ADDRESS        = $2006
PPU_DATA           = $2007
SND_MASTERCTRL_REG = $4015

PTR   = $10          ; destination pointer
LEFT  = $12          ; bytes remaining in the current record
; PHASE = 1 means controller 2 is buffered for the next call.
PHASE = $13
TILE  = $20          ; 16 bytes: one tile while it is rewritten

.segment "STAGE2"
  ; Discard the old stack. The first record fills $0160-$01DF,
  ; leaving $01E0-$01FF for return addresses and saved registers.
  ldx #$ff
  txs
  lda #0
  sta PPU_CTRL_REG2  ; display off while the stream is read
  sta SND_MASTERCTRL_REG        ; sound off
  sta PHASE
record:
  jsr getbyte                   ; record header: address low byte
  sta PTR
  jsr getbyte                   ; address high byte
  sta PTR+1
  beq done                      ; a zero high byte ends the stream
  jsr getbyte                   ; number of data bytes
  sta LEFT
: jsr getbyte
  ldy #0
  sta (PTR),y                   ; store one data byte
  inc PTR                       ; advance the 16-bit pointer
  bne :+
  inc PTR+1
: dec LEFT
  bne :--
  beq record                    ; LEFT reached zero, so BEQ always branches.

done:
  ; Luigi is drawn with the green enemies' palette, now holding his own colours in a different order
  ; (white, skin, green). The objects that use only that palette are redrawn to match: in each of
  ; their tiles colour 1 becomes 3, 2 becomes 1 and 3 becomes 2, so they look as they did before.
  ; The Disk System keeps the tiles in RAM, and the display is off, so they can be rewritten here.
  ; With bit planes p0 and p1, the new planes are p0 XOR p1 and p0.
  lda #0
  sta PPU_CTRL_REG1  ; NMI off: nothing else may touch the PPU address while tiles are rewritten
  ldx #NTILES-1
tile:
  lda tiles,x
  pha
  lsr
  lsr
  lsr
  lsr
  sta PTR+1          ; tile address in the sprite pattern table: tile number times 16
  pla
  asl
  asl
  asl
  asl
  sta PTR
  jsr setaddr
  lda PPU_DATA       ; the first read after setting the address returns a stale byte
  ldy #0
: lda PPU_DATA
  sta TILE,y         ; 8 bytes of plane 0, then 8 bytes of plane 1
  iny
  cpy #16
  bne :-
  jsr setaddr
  ldy #0
: lda TILE,y
  eor TILE+8,y
  sta PPU_DATA       ; new plane 0 = p0 XOR p1
  iny
  cpy #8
  bne :-
  ldy #0
: lda TILE,y
  sta PPU_DATA       ; new plane 1 = p0
  iny
  cpy #8
  bne :-
  dex
  bpl tile
  ; Restore the original zero-page LDA in PowerUpObjHandler.
  lda #$a5
  sta $9c9d
  ; Clear the completion flag set during the trigger setup.
  ; Leaving it set starts the game on the second quest.
  lda #0
  sta $07fc
  ; Enter the BIOS reset handler. The warm-start flag preserves the
  ; patched program by skipping the disk load.
  jmp ($fffc)

getbyte:
  lda PHASE
  eor #1                        ; alternate between pad 1 and pad 2
  sta PHASE
  beq :+                        ; Reuse controller 2 from the last BIOS read.
  jsr FDSBIOS_VINTWAIT          ; Fetch the next pair and return controller 1 first.
  jsr FDSBIOS_READPADS
  lda READPADS_CTL1
  rts
: lda READPADS_CTL2
  rts



setaddr:
  lda PTR+1
  sta PPU_ADDRESS
  lda PTR
  sta PPU_ADDRESS
  rts

tiles:               ; tiles used only by enemies drawn with sprite palette 1
  .byte $e5, $e6, $eb, $ec, $ed, $ee                                               ; Piranha Plant
  .byte $b8, $b9, $ba, $bb, $bc, $bd                                               ; Lakitu
  .byte $7c, $7d, $d1, $8c, $d3, $d2, $89, $88, $8b, $8a, $d5, $d4, $e3, $e2       ; Hammer Brother
  .byte $d6, $d9                                                                   ; Fire Flower
NTILES = * - tiles
