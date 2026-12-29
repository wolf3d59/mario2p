; Dark Luigi: a scripted chaser for the cartridge build. He follows Luigi's route from the recorded full run
; (dark/route.py), which is stored by position, so he only ever goes forward. What is left of him dissolves
; into black over six tiles, for good (the game never scrolls back). If he reaches Mario it is a hit.
; How fast: he adapts to the player's own recent pace. In 8-4 he runs at the player's average pace of the whole
; game measured against the recorded run: play it better than the rest and he cannot catch up.
; This runs from its own 8 KB bank at $A000 with the route's bank at $8000; the trampoline in board RAM puts
; the game's banks back. All X values here are the game's + 512, so nothing left of the start is negative.
.include "smb_nes.inc"
MMC3_SELECT = $8000
MMC3_BANK   = $8001
CODEBANK    = 2
LIVES       = 63                ; to start with
START_DELAY = 150               ; frames between Mario's first step and his
FLOOR       = $0080             ; 1/256 px a frame: his slowest,
CEIL        = $0260             ; his fastest on the screen (Mario runs $0280),
CATCHUP     = $02C0             ; and off it
CRAWL       = $0040             ; while Mario flashes after a hit, or has to double back
FADE_W      = 44                ; px, as in build.py
T0   = $00
T1   = $02
PTR  = $04
KPTR = $06
.segment "VARS"
LastFC: .res 1
State:  .res 1                  ; 0 new area, 1 waiting, 2 running
Delay:  .res 1
Trail:  .res 1                  ; 1 = no recorded route here: he goes where Mario went
Last:   .res 1                  ; 1 = 8-4
RX0:    .res 2                  ; the route: first X, last X, bank, offset in it
RX1:    .res 2
RBank:  .res 1
ROff:   .res 2
DXf:    .res 1                  ; where he is
DX:     .res 2
DY:     .res 1
Pose:   .res 1
MX:     .res 2                  ; Mario
SL:     .res 2                  ; the screen's left edge
OnScr:  .res 1
Night:  .res 1                  ; the backdrop is black here
Set:    .res 1                  ; first tile bank of this scenery
FX:     .res 2                  ; the fade: black up to here
SX:     .res 2                  ; next column to be made solid,
EX:     .res 2                  ; next one to be made fadeable
StartX: .res 2
MaxX:   .res 2                  ; how far Mario has got
RefX:   .res 2
Prog:   .res 1
Tick:   .res 1
Pace:   .res 2                  ; Mario's pace lately, 1/256 px a frame
Vel:    .res 2
TasT:   .res 4                  ; time the recorded run took for what Mario has covered, 1/256 frame
PlayT:  .res 3                  ; time Mario took for it, frames
Ratio:  .res 2                  ; the one over the other, 1/256
Time:   .res 2
RecY:   .res 1                  ; what Lookup found
RecP:   .res 1
RecT:   .res 2
Hit:    .res 1
Seed:   .res 1
Wrong:  .res 1                  ; how many notes have been spoiled,
Which:  .res 64                 ; and which, in order
Heavy:  .res 1                  ; how much the song is held back, 1/256,
Held:   .res 1                  ; and what has added up
NoteTab: .res 102               ; the music's note table, to be spoiled
.align 256
TY:     .res 256                ; Mario's trail by X / 4
TG:     .res 256
.segment "SHADOW"
Shadow: .res 2048               ; the tiles of both nametables, 32 bytes a column

.segment "P_CORE"
        jsr Tramp
        .res 9, $EA
.segment "P_TITLE"              ; DrawTitleScreen, run at every screen load: its data is in the tiles that the fade replaces
        jsr PlainTiles
.segment "P_SHCOL"              ; RenderAreaGraphics has a column ready
        jsr KeepColumn
.segment "P_MUS1"               ; the music (not the sound effects) reads its notes from the copy
        jsr MusSqu1
.segment "P_MUS2"
        jsr MusSqu2
.segment "P_MUST"
        jsr MusTri
.segment "P_LIVES"              ; a new game
        .byte LIVES - 1
.segment "TRAMP"
Tramp:  jsr GameRoutines
        lda #CODEBANK
        jsr Map7
        jsr Dark
        lda #6
        sta MMC3_SELECT
        lda #0
        sta MMC3_BANK
        lda #1
        jsr Map7
        lda Hit
        beq :+
        jmp InjurePlayer
Map7:   ldx #7
        stx MMC3_SELECT
        sta MMC3_BANK
:       rts
PlainTiles:
        lda #5
        sta MMC3_SELECT
        lda #7
        sta MMC3_BANK
        ldx #101                ; and the music is in tune again
:       lda FreqRegLookupTbl,x
        sta NoteTab,x
        dex
        bpl :-
        lda #0
        sta Wrong
        sta Heavy
        lda OperMode
        rts
MusSqu2: ldx #4
        bne MusNote
MusTri: ldx #8
        bne MusNote
MusSqu1: ldx #0
MusNote: tay
        lda OperMode            ; got away (flagpole, axe) or the title: the right notes at once
        cmp #1
        bne @right
        lda GameEngineSubroutine
        cmp #4
        beq @right
        cmp #5
        beq @right
        lda NoteTab+1,y
        beq :+                  ; a rest
        sta $4002,x
        lda NoteTab,y
        ora #$08
        sta $4003,x
:       rts
@right: lda FreqRegLookupTbl+1,y
        beq :-
        sta $4002,x
        lda FreqRegLookupTbl,y
        ora #$08
        sta $4003,x
        rts
KeepColumn:                     ; Y = the buffer's offset + 26
        lda CurrentNTAddr_High
        and #4
        sta @to+2
        lda CurrentNTAddr_Low
        pha
        and #$18
        lsr
        lsr
        lsr
        ora @to+2
        ora #>Shadow
        sta @to+2
        pla
        asl
        asl
        asl
        asl
        asl
        sta @to+1
        ldx #25
:       lda VRAM_Buffer2+2,y
@to:    sta Shadow,x
        dey
        dex
        bpl :-
        tya
        clc
        adc #29                 ; what the replaced code did: three on from the end
        tay
        rts

.macro SUB16 m1, m2               ; A:X = m1 - m2 (X low), carry as sbc
        lda m1
        sec
        sbc m2
        tax
        lda m1+1
        sbc m2+1
.endmacro
.macro CMP16 m1, m2
        lda m1
        cmp m2
        lda m1+1
        sbc m2+1
.endmacro
.macro ADDI m1, n
        lda m1
        clc
        adc #<(n)
        sta m1
        lda m1+1
        adc #>(n)
        sta m1+1
.endmacro
.macro MOV16 m1, m2
        lda m2
        sta m1
        lda m2+1
        sta m1+1
.endmacro

.segment "CODE"
Dark:   lda #0
        sta Hit
        lda OperMode            ; the title screen: a new player
        bne :++
        sta State
        ldx #12
:       lda NewTab,x
        sta Pace,x
        dex
        bpl :-
        rts
:       ldx LastFC
        inx
        stx T0
        lda FrameCounter
        sta LastFC
        cmp T0
        beq :+
        lda #0                  ; frames went by without us: another area was loaded
        sta State
:       lda Player_X_Position
        sta MX
        lda Player_PageLoc
        clc
        adc #2
        sta MX+1
        lda ScreenLeft_X_Pos
        sta SL
        lda ScreenLeft_PageLoc
        clc
        adc #2
        sta SL+1
        lda GameEngineSubroutine
        cmp #8
        beq Play
        lda State               ; something scripted goes on (growing, flagpole, dying) and the game stands still
        cmp #2
        bne :+
        jmp Draw
:       rts
Play:   lda State
        bne :+
        jmp Setup
:       jsr Watch
        lda State
        cmp #2
        beq Run
        lda Delay               ; the clock starts with Mario's first step
        cmp #START_DELAY
        bne :+
        lda MX
        cmp StartX
        beq @no
:       dec Delay
        bne @no
        inc State
        lda SL                  ; he comes in from the left edge
        sec
        sbc #24
        sta DX
        lda SL+1
        sbc #0
        sta DX+1
        lda Last
        beq :+
        CMP16 StartX, DX        ; (8-4: from where Mario started, if that is further back)
        bcs :+
        MOV16 DX, StartX
:       jsr Where
        lda RecY
        sta DY
        jmp FadeReset
@no:    rts
Run:    CMP16 DX, MX            ; sent far back by a maze: he starts again too
        bcc :+
        SUB16 DX, MX
        cmp #2
        bcc :+
        lda #0
        sta State
        rts
:       jsr Speed
        jsr Where
        jsr Glide
        jsr Detune
        jsr Drag
        jsr Fade
        jsr Draw
; ---- caught? ----
        lda DX
        clc
        adc #10
        tax
        lda DX+1
        adc #0
        cpx MX
        sbc MX+1
        bcc :+
        lda InjuryTimer
        ora StarInvincibleTimer
        bne :+
        inc Hit
:       rts
NewTab: .word $0140, 0          ; Pace, Vel
        .byte 0, 0, 3, 0        ; TasT: 768 frames
        .byte 0, 4, 0           ; PlayT: 1024
        .word $00C0             ; Ratio

; ---- a new area ------------------------------------------------------------------------------------
Setup:  MOV16 StartX, MX
        MOV16 MaxX, MX
        sta RefX+1
        lda MX
        and #$FE
        sta RefX
        lda #START_DELAY
        sta Delay
        lda #1
        sta State
        sta Trail
        lda #0
        sta Last
        sta DXf
        sta Time
        sta Time+1
        sta Prog
        sta Tick
        ldy BackgroundColorCtrl
        bne :+
        ldy AreaType
:       lda NightTab,y
        sta Night
        ldx #16                 ; tile banks: 16 day, 48 night, 80 castle, 112 water
        tay
        beq :+
        ldx #48
:       lda AreaType
        bne :+
        ldx #112
:       cmp #3
        bne :+
        ldx #80
:       stx Set
        lda WorldNumber
        cmp #7
        bne :+
        lda LevelNumber
        cmp #3
        bne :+
        inc Last
        jsr Average
:       jsr Palette
        lda #<Routes            ; the last fitting entry wins: they are sorted by where they start
        sta PTR
        lda #>Routes
        sta PTR+1
@next:  ldy #0
        lda (PTR),y
        cmp #$FF
        beq @done
        cmp WorldNumber
        bne @skip
        iny
        lda (PTR),y
        cmp LevelNumber
        bne @skip
        iny
        lda (PTR),y
        cmp AreaPointer
        bne @skip
        iny                     ; starts at most 32 px ahead of Mario?
        lda StartX
        clc
        adc #32
        tax
        lda StartX+1
        adc #0
        sta T0
        txa
        cmp (PTR),y
        iny
        lda T0
        sbc (PTR),y
        bcc @skip
        ldy #3
        ldx #0
        stx Trail
@cp:    lda (PTR),y
        sta RX0,x
        iny
        inx
        cpx #7
        bne @cp
@skip:  lda PTR
        clc
        adc #10
        sta PTR
        bcc @next
        inc PTR+1
        bne @next
@done:  rts
NightTab: .byte 0,0,1,1,1,0,1,1

Palette:                        ; sprite palette 1: black, or a very dark violet where the backdrop is black
        ldx VRAM_Buffer1_Offset
        ldy #0
        lda Night
        beq :+
        ldy #11
:       lda PalTab,y
        sta VRAM_Buffer1,x
        inx
        iny
        cpy #11
        beq :+
        cpy #18
        bne :-
:       dex
        stx VRAM_Buffer1_Offset
        rts
PalTab: .byte $3F,$03,$01,$0F   ; (by day snow and water have no black in palette 0; the dark needs it)
        .byte $3F,$15,$03,$0F,$0F,$0F,0
        .byte $3F,$15,$03,$03,$0F,$03,0

; Ratio = TasT / PlayT
Average:
        lda TasT+1
        sta T0
        lda TasT+2
        sta T0+1
        lda TasT+3
        sta T1
        lda PlayT
        sta PTR
        lda PlayT+1
        sta PTR+1
        ldx PlayT+2
@norm:  cpx #0                  ; both into 15 bits
        bne @half
        lda PTR+1
        ora T0+1
        bmi @half
        lda T1
        beq @div
@half:  txa
        lsr
        tax
        ror PTR+1
        ror PTR
        lsr T1
        ror T0+1
        ror T0
        jmp @norm
@div:   ldy #0                  ; the whole part, at most 3
@w:     CMP16 T0, PTR
        bcc @frac
        jsr @sub
        iny
        cpy #3
        bne @w
@frac:  sty Ratio+1
        ldy #8
@bit:   asl T0
        rol T0+1
        CMP16 T0, PTR
        bcc :+
        jsr @sub
        sec
:       rol Ratio
        dey
        bne @bit
        rts
@sub:   lda T0
        sec
        sbc PTR
        sta T0
        lda T0+1
        sbc PTR+1
        sta T0+1
        rts

; ---- what the route says at X = T0: C=1 if it does not go there ----------------------------------------
Lookup: lda Trail
        bne @no
        CMP16 T0, RX0
        bcs :+
        MOV16 T0, RX0
:       CMP16 RX1, T0
        bcc @no
        SUB16 T0, RX0           ; a record is 4 bytes for 2 px
        sta PTR+1
        txa
        and #$FE
        asl
        sta PTR
        rol PTR+1
        lda PTR
        clc
        adc ROff
        sta PTR
        lda PTR+1
        adc ROff+1
        pha
        and #$1F
        ora #$80
        sta PTR+1
        lda #6
        sta MMC3_SELECT
        pla
        lsr
        lsr
        lsr
        lsr
        lsr
        clc
        adc RBank
        sta MMC3_BANK
        ldy #3
:       lda (PTR),y
        sta RecY,y
        dey
        bpl :-
        clc
        rts
@no:    sec
        rts

; his height and pose where he is now
Where:  MOV16 T0, DX
        jsr Lookup
        bcc Legs
        lda #1
        sta Trail               ; the recorded route ends here (it left by a pipe): Mario's steps from now on
        lda DX
        sta T0
        lda DX+1
        lsr
        ror T0
        lsr
        ror T0
        ldx T0
        lda TY,x
        sta RecY
        lda TG,x
        sta RecP
Legs:   lda RecP                ; jumping and swimming as recorded; anything else is running, legs by distance
        cmp #$20
        beq @ok
        cmp #$80
        beq @ok
        cmp #$28
        bcc @run
        cmp #$40
        bcc @ok
        cmp #$88
        bcc @run
        cmp #$A0
        bcc @ok
@run:   ldy #0
        cmp #$60                ; small?
        bcc :+
        cmp #$C8
        bcs :+
        ldy #$60
:       sty T0
        lda DX
        lsr
        lsr
        lsr
        and #3
        tax
        lda T0
        clc
        adc Steps,x
@ok:    sta Pose
        rts
Steps:  .byte 0, 8, 16, 8

Glide:  lda OnScr               ; no jumps in his height while he can be seen
        beq @set
        lda RecY
        sec
        sbc DY
        bcc @up
        cmp #7
        bcc @set
        lda #6
        bne @add
@up:    cmp #$FA
        bcs @set
        lda #$FA
@add:   clc
        adc DY
        sta DY
        rts
@set:   lda RecY
        sta DY
        rts

; ---- the player: trail, pace, and time against the recorded run ------------------------------------------
Watch:  lda MX
        sta T0
        lda MX+1
        lsr
        ror T0
        lsr
        ror T0
        ldx T0
        lda Player_Y_Position
        ldy Player_Y_HighPos
        beq @top                ; above the screen
        dey
        beq :+
        lda #$D8                ; in a pit
        bne :+
@top:   lda #$10
:       sta TY,x
        sta TY+1,x
        lda PlayerGfxOffset
        sta TG,x
        sta TG+1,x
        SUB16 MX, MaxX          ; new ground?
        bcc @pace
        bne @far
        cpx #0
        beq @pace
        cpx #5
        bcs @far
        txa
        clc
        adc Prog
        sta Prog
@far:   MOV16 MaxX, MX
@pace:  inc Tick
        lda Tick
        and #15
        bne @time
        lda #0                  ; Pace += (Prog * 16 - Pace) / 16
        sta T0+1
        lda Pace
        sta T0
        lda Pace+1
        ldy #4
:       lsr
        ror T0
        dey
        bne :-
        sta T0+1
        lda Pace
        clc
        adc Prog
        tax
        lda Pace+1
        adc #0
        tay
        txa
        sec
        sbc T0
        sta Pace
        tya
        sbc T0+1
        sta Pace+1
        lda #0
        sta Prog
@time:  lda Last
        bne @out
        MOV16 T0, RefX
        jsr Lookup
        bcs @out
        inc PlayT
        bne :+
        inc PlayT+1
        bne :+
        inc PlayT+2
:       lda #3
        sta T1
@l:     lda RefX                ; every 2 px of new ground
        clc
        adc #1
        tax
        lda RefX+1
        adc #0
        cpx MaxX
        sbc MaxX+1
        bcs @out
        MOV16 T0, RefX
        jsr Lookup
        bcs @out
        ldx #0
        lda TasT
        adc RecT
        sta TasT
        lda TasT+1
        adc RecT+1
        sta TasT+1
        bcc :+
        inc TasT+2
        bne :+
        inc TasT+3
:       ADDI RefX, 2
        dec T1
        bne @l
@out:   rts

Spots:  .byte 3                 ; castles whose way on goes back a bit: world - 1, first and last X (+ 512) of the dead end
        .word 1536+512, 1600+512
        .byte $FF
; ---- how far this frame -------------------------------------------------------------------------------
Speed:  CMP16 DX, SL
        lda #0
        rol
        sta OnScr
        lda InjuryTimer
        beq :+
        lda #<CRAWL
        ldx #>CRAWL
        jmp @go
:       lda Last
        beq @chase
        lda Trail
        bne @lt
        lda Time                ; 8-4: the recorded run's own time, at the player's average rate
        clc
        adc Ratio
        sta Time
        lda Time+1
        adc Ratio+1
        sta Time+1
        lda #4
        sta T1
@step:  MOV16 T0, DX
        jsr Lookup
        bcs @end
        CMP16 Time, RecT
        bcc @end
        lda Time
        sbc RecT
        sta Time
        lda Time+1
        sbc RecT+1
        sta Time+1
        lda #0
        sta DXf
        ldx #2
        stx Vel+1
        jsr @move
        dec T1
        bne @step
@end:   rts
@lt:    lda Ratio+1             ; off the route: 1.5 px a frame at that rate
        lsr
        tax
        lda Ratio
        ror
        clc
        adc Ratio
        pha
        txa
        adc Ratio+1
        tax
        pla
        jmp @go

@chase: lda OnScr               ; Mario has to double back (4-4 is built that way): he creeps on
        beq :+
        SUB16 MaxX, MX
        bne @creep
        cpx #17
        bcs @creep
        ldy #0                  ; or is at a place where he will have to
@spot:  lda Spots,y
        bmi :+
        cmp WorldNumber
        bne @next
        lda LevelNumber
        cmp #3
        bne @next
        lda MaxX
        cmp Spots+1,y
        lda MaxX+1
        sbc Spots+2,y
        bcc @next
        lda MaxX
        cmp Spots+3,y
        lda MaxX+1
        sbc Spots+4,y
        bcc @creep
@next:  iny
        iny
        iny
        iny
        iny
        bne @spot
@creep: lda #<CRAWL
        ldx #>CRAWL
        jmp @go
:       MOV16 T1, Pace
        lsr                     ; T0 = Pace / 8
        sta T0+1
        lda T1
        ror
        sta T0
        lsr T0+1
        ror T0
        lsr T0+1
        ror T0
        lda OnScr
        beq @behind
        SUB16 MX, DX
        bcc @near
        bne @wide
        cpx #56
        bcc @near
        cpx #112
        bcc @clamp              ; in between: exactly the player's pace
@wide:  jsr @more
        jmp @clamp
@near:  lda T1                  ; close: a little slower than the player has been
        sec
        sbc T0
        sta T1
        lda T1+1
        sbc T0+1
        sta T1+1
@clamp: ldy #0
        beq @lim
@behind: jsr @more              ; not to be seen: he makes up ground
        jsr @more
        ADDI T1, $40
        ldy #2
@lim:   lda T1
        cmp Lims,y
        lda T1+1
        sbc Lims+1,y
        bcc :+
        lda Lims,y
        sta T1
        lda Lims+1,y
        sta T1+1
:       lda T1
        cmp #<FLOOR
        lda T1+1
        sbc #>FLOOR
        bcs :+
        lda #<FLOOR
        sta T1
        lda #>FLOOR
        sta T1+1
:       lda OnScr
        bne :+
        lda DX                  ; more than 96 px behind the screen: faster still
        clc
        adc #96
        tax
        lda DX+1
        adc #0
        cpx SL
        sbc SL+1
        bcs :+
        inc T1+1
:       lda T1
        ldx T1+1
@go:    stx Vel+1
        clc
        adc DXf
        sta DXf
        bcc @move
        inc Vel+1
@move:  lda Vel+1               ; never past Mario
        beq @rts
        lda DX
        clc
        adc #6
        tax
        lda DX+1
        adc #0
        cpx MX
        sbc MX+1
        bcs @rts
        lda DX
        clc
        adc Vel+1
        sta DX
        bcc @rts
        inc DX+1
@rts:   rts
@more:  lda T1
        clc
        adc T0
        sta T1
        lda T1+1
        adc T0+1
        sta T1+1
        rts
Lims:   .word CEIL, CATCHUP

; ---- the music ---------------------------------------------------------------------------------------------
; The trick is from github.com/anderrh/geometrydash, level 4 (spooky.asm): a copy of the note table in RAM in
; which one random note after another is replaced by a neighbour, 1 to 3 up or 1 to 5 down. Here the number of
; spoiled notes follows how close he is, and they are put right again, last one first, as Mario gets away.
Detune: lda #0
        sta T0
        lda OnScr
        beq @have
        SUB16 MX, DX
        bne @have
        cpx #126
        bcs @have
        stx T0
        lda #126
        sec
        sbc T0
        lsr
        cmp #56
        bcc :+
        lda #56
:       sta T0
@have:  ldx Wrong
        cpx T0
        beq @out
        bcc @spoil
        dex                     ; one note back
        stx Wrong
        ldy Which,x
        lda FreqRegLookupTbl,y
        sta NoteTab,y
        lda FreqRegLookupTbl+1,y
        sta NoteTab+1,y
@out:   rts
@spoil: jsr Random              ; one of the notes that songs use, by pitch
        and #63
        cmp #NOTES
        bcs @out                ; (no luck: next frame. Trying again here could go round for ever)
        sta T0
        tay
        lda Scale,y
        ldx Wrong
        sta Which,x
        inc Wrong
        sta T0+1
        jsr Random
        and #7
        cmp #3
        bcs @down
        adc #1                  ; up 1-3
        adc T0
        cmp #NOTES
        bcc @src
        lda #NOTES-1
        bne @src
@down:  sbc #2                  ; down 1-5
        sta T1
        lda T0
        sec
        sbc T1
        bcs @src
        lda #0
@src:   tay
        ldx Scale,y
        ldy T0+1
        lda NoteTab,x
        sta NoteTab,y
        lda NoteTab+1,x
        sta NoteTab+1,y
        rts
; The song also runs down like a carousel when he is very close: now and then every voice's count is held for a
; frame. From 64 px on, down to a bit over half speed; it gives way and picks up again little by little.
SLOW = 64
Drag:   ldy #0
        lda OnScr
        beq @have
        SUB16 MX, DX
        bne @have
        cpx #SLOW
        bcs @have
        stx T0
        lda #SLOW
        sbc T0                  ; (carry clear: one less)
        asl
        tay
@have:  cpy Heavy
        beq @hold
        bcs @more
        dec Heavy
        jmp @hold
@more:  inc Heavy               ; (it sinks three times as fast as it recovers)
        cpy Heavy
        beq @hold
        inc Heavy
        cpy Heavy
        beq @hold
        inc Heavy
@hold:  lda AreaMusicBuffer     ; only the level's own song, never the jingles that the game waits for
        beq @out
        lda EventMusicBuffer
        bne @out
        lda Held
        clc
        adc Heavy
        sta Held
        bcc @out
        inc Squ2_NoteLenCounter
        inc Squ1_NoteLenCounter
        inc Tri_NoteLenCounter
        inc Noise_BeatLenCounter
@out:   rts
Random: lda Seed
        asl
        asl
        adc Seed
        adc #$35
        eor PseudoRandomBitReg+1
        sta Seed
        lsr
        lsr
        eor Seed
        rts
.include "scale.inc"

; ---- the dark -------------------------------------------------------------------------------------------
; Eight tiles per kind of picture (sky, ground, bricks) stand for the eight columns of a 64 px cycle, and 32
; tile banks hold every 2 px position of the fade in that cycle: it slides by switching banks. A column is
; written twice: when the fade gets to it, and once it is all black.
FadeReset:
        lda SL                  ; from out of sight on the left
        and #$F8
        sec
        sbc #64
        sta FX
        sta SX
        sta EX
        lda SL+1
        sbc #0
        sta FX+1
        sta SX+1
        sta EX+1
NoFade: rts
Fade:   lda FX                  ; all of it out of sight? then on from the screen's edge
        clc
        adc #72
        tax
        lda FX+1
        adc #0
        cpx SL
        sbc SL+1
        bcs :+
        jsr FadeReset
:       lda VRAM_Buffer1_Offset
        cmp #24
        bcs NoFade
; move on by at most 3 px, up to 36 px behind him, and no further than the columns written allow
        ldy #3
@adv:   lda FX
        clc
        adc #36
        tax
        lda FX+1
        adc #0
        cpx DX
        sbc DX+1
        bcs @moved
        lda FX                  ; FX < EX - FADE_W ?
        clc
        adc #FADE_W
        tax
        lda FX+1
        adc #0
        cpx EX
        sbc EX+1
        bcs @moved
        SUB16 FX, SX            ; FX < SX + 11 ?
        bne :+
        cpx #11
        bcs @moved
:       inc FX
        bne :+
        inc FX+1
:       dey
        bne @adv
@moved: lda #5
        sta MMC3_SELECT
        lda FX
        and #$3F
        lsr
        clc
        adc Set
        sta MMC3_BANK
        SUB16 FX, SX            ; a column to finish? (FX >= SX + 8)
        bcc @new
        bne @solid
        cpx #8
        bcs @solid
@new:   lda FX                  ; one to begin? (EX < FX + 47: the banks round down)
        clc
        adc #47
        tax
        lda FX+1
        adc #0
        sta T0+1
        stx T0
        CMP16 EX, T0
        bcc @begin
        rts
@solid: MOV16 T0, SX
        ADDI SX, 8
        lda #$C0+26
        jsr Head
        ldy #$27
        lda Night
        beq :+
        ldy #$24
:       tya
        sta VRAM_Buffer1+3,x
        inx
        jmp Tail
@begin: MOV16 T0, EX
        ADDI EX, 8
        lda #$80+26
        jsr Head
        lda T0                  ; its tiles: Shadow + column * 32
        and #$38
        asl
        asl
        sta PTR
        lda T0
        lsr
        lsr
        lsr
        and #7
        sta T1                  ; which of the eight
        lda T0+1
        and #1
        asl
        asl
        sta PTR+1
        lda T0
        rol
        rol
        rol
        and #3
        ora PTR+1
        ora #>Shadow
        sta PTR+1
        lda Set                 ; which tiles have a fading version here
        lsr
        lsr
        lsr
        lsr
        lsr
        clc
        adc #>Kinds
        sta KPTR+1
        ldy #0
        sty KPTR
@tile:  sty T1+1
        lda (PTR),y
        sta T0
        tay
        lda (KPTR),y
        beq @asis
        ora T1
        bne @put
@asis:  lda T0
@put:   sta VRAM_Buffer1+3,x
        inx
        ldy T1+1
        iny
        cpy #26
        bne @tile
Tail:   lda #0
        sta VRAM_Buffer1+3,x
        inx
        inx
        inx
        stx VRAM_Buffer1_Offset
        rts
; address and A = length of the column at T0
Head:   ldx VRAM_Buffer1_Offset
        sta VRAM_Buffer1+2,x
        lda T0+1
        and #1
        asl
        asl
        ora #$20
        sta VRAM_Buffer1,x
        lda T0
        lsr
        lsr
        lsr
        ora #$80
        sta VRAM_Buffer1+1,x
        rts

; ---- him ------------------------------------------------------------------------------------------
NoDraw: rts
Draw:   SUB16 DX, SL
        bne NoDraw
        cpx #$F0
        bcs NoDraw
        stx T1
        ldx Pose
        ldy #0
        lda DY
        sta T0+1
@row:   lda T0+1
        sta $0228,y
        sta $022C,y
        clc
        adc #8
        sta T0+1
        lda #1
        sta $022A,y
        sta $022E,y
        lda T1
        sta $022B,y
        clc
        adc #8
        sta $022F,y
        lda PlayerGraphicsTable,x
        sta $0229,y
        lda PlayerGraphicsTable+1,x
        sta $022D,y
        inx
        inx
        tya
        clc
        adc #8
        tay
        cmp #32
        bne @row
        ldy #6                  ; sprite 0 is free: his eyes
        lda $0229               ; (small: the upper half is blank)
        cmp #$FC
        bne :+
        ldy #19
:       tya
        clc
        adc DY
        sta $0200
        lda #TILE_EYES
        sta $0201
        lda #$02
        sta $0202
        lda T1
        clc
        adc #6
        sta $0203
        rts
.include "routes.inc"
.align 256
Kinds:  .incbin "kinds.bin"
