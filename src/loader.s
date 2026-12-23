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
PPU_CTRL_REG2      = $2001
SND_MASTERCTRL_REG = $4015

PTR   = $10          ; destination pointer
LEFT  = $12          ; bytes remaining in the current record
; PHASE = 1 means controller 2 is buffered for the next call.
PHASE = $13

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

