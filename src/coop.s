; Simultaneous 2-player (Mario + Luigi) patch for Super Mario Bros on the FDS.
;
; The game continues to have just one "player object".  A second shadow buffer holds
; each per-player variable and live and shadow buffers are exchanged once per frame.
;
;   frame:  pass 1: GameRoutines for the live player (input, physics, collision)
;           swap    live <-> shadow variables as well as controllers
;           pass 2: GameRoutines for the other player
;           GameEngine (unchanged): enemies, platforms, items meet the live player
;                                   live player has its sprite drawn
;
; Each player moves every frame; enemy collision and drawing alternate at 30Hz
; While GameEngineSubroutine < 8 (level entrance, pipes, vine, flagpole, life loss)
; neither player is swapped: the other player is made a clone of the live player.
; The two only diverge when control returns.
;
; Build options:  -D DUALDRAW draws both players every frame (new OAM layout below)

; -D NES=1 builds for the cartridge (Super Mario Bros., NROM) in place of the Disk System game.
; The addresses come from smb_nes.inc and coop-nes.cfg. The patched cartridge is an MMC3 board (mapper 4):
; its scanline interrupt takes the place of the disk system's timer, and its 8 KB of RAM at $6000 hold the
; new code, copied there at reset (Boot) from a second 8 KB of tile ROM. The program ROM is full.
; -D PAL=1 with NES=1: the European cartridge. Its code is the same at every place the patch touches,
; some of it at other addresses (smb_pal.inc, coop-pal.cfg).
.ifdef PAL
.include "smb_pal.inc"
.elseif .defined(NES)
.include "smb_nes.inc"
.else
.include "smb_fds.inc"
.endif

; -D MODE=0 (hard): losing a life costs both brothers the level, as in the first release.
; -D MODE=1 (medium): the brother who dies sits out. The other plays on alone and both are back when the
;   level is cleared (or when the one left dies too, which costs the life).
; -D MODE=2 (easy): the same, and the brother who sat out is also back after any pipe, vine or other
;   sequence the game plays by itself.
; MODE 1 and 2 use the room of the title screen's world select (B, after the game has been beaten).
.ifndef MODE
MODE = 0
.endif
.ifndef DUALDRAW
DUALDRAW = 0
.endif
.ifndef LIFTSINK
LIFTSINK = 2
.endif
; intuited from label map
.ifdef PAL
LargePlatformBoundBox = $E27B
FBALL_BCC           = $B629
.elseif .defined(NES)
LargePlatformBoundBox = $E273
FBALL_BCC           = $B629     ; the BCC in ProcFireball_Bubble
.else
LargePlatformBoundBox = $C278
FBALL_BCC           = $9631
.endif

; note: $013A-$015F wiped at area load, $0160-62 survive.
SHADOW      = $013A
                            ; $0134-$0139 hold the score and timer digits and are
                            ; not available.
; intuited from the FDS label map
.ifdef NES
UpdateTopScore      = $8F97
VRAM_AddrTable_Low  = $805A
VRAM_AddrTable_High = $806D
.else
UpdateTopScore      = $6F9D
VRAM_AddrTable_Low  = $605F
VRAM_AddrTable_High = $6072
.endif
A_Button = $80
B_Button = $40
Start_Button = $10

; Shadow copy. Copies runs of adjacent variables in loops during Exchange.
IZP    = 0                      ; 10 zero-page variables (ZpTab)
IP4    = 10                     ;  7 variables at $03A1-$04A0 (P4Tab)
IP7    = 17                     ; 15: $0700-$070E, physics and animation state
; 5: $0781-$0785, the player's timers (animation, jump/swim, running, block bounce,
; side collision)
ITIMER = 32
ICROUCH = 37                    ;  1: CrouchingFlag
; 3: PlayerSize, Player_Pos_ForScroll, PlayerStatus. These are never cloned.
ISIZE  = 38
NSWAP  = 41
NTIMER = 5
IXPOS  = IZP + 6

; DUALDRAW: sprites $28-$47 are reserved for the shadow player
LUIGI_OAM   = $28

; ----------------------------------------------------------------------------------
; GameCoreRoutine beginning (replace "use CurrentPlayer's pad; jsr GameRoutines")
.segment "P_CORE"
        ; Live = 1 means Luigi's variables occupy the game's addresses. Live = 0
        ; means Mario's
        lda Live
        beq :+
        ; Luigi is the live character now: swap to controller 2
        jsr SwapPads
:       jsr TwoPass             ; run the player code for both players
        nop                     ; pads the patch to the 12 bytes it replaces

; ScrollHandler expects the lock value in A and its zero test in Z.
; Substitute a three-byte JSR for LDA ScrollLock.
.segment "P_SCROLL"
        jsr ScrollCheck

; Fetch the original sprite attributes and apply the live player's
; palette bit before returning to RenderPlayerSub.
.segment "P_ATTR"
        jsr PlayerAttr

; JumpspringHandler already tests the current A button. Its second
; test normally rejects a press that began on an earlier frame.
.segment "P_SPRING"
        ; Force Z = 1 for the previous-button test.
        and #$00
                                ; The spring samples only the pass-2 player.
                                ; A press can start during pass 1 and be
                                ; recorded before the spring sees it.
                                ; Accept a held A during the bounce window
                                ; so either player can get the high bounce
                                ; regardless of frame parity.

.if DUALDRAW
; Reserve eight OAM entries for pass 1. Start the shuffle at $48.
; The three displacements must total $B8 so each offset returns to
; its starting point after three frames. Keep each object's entries
; contiguous in all three phases.
.segment "P_SHUF"
        lda #LUIGI_OAM+$20      ; the preset changes from $28 to $48
.segment "P_SHUFAMT"
        ; SprShuffleAmt+0 changes from $58 to $38, so that $38+$48+$38 = $B8
        .byte $38
.segment "P_SPROFS"
        ; Initial OAM byte offsets in table order: player, enemies 0-4,
        ; slots 5 and 6, blocks, bubbles and fireballs.
        .byte $04,   $48,$60,$80,$98,$b0,     $c8,  $c8, $e0,$f0,  $f0,$f4,$f8,      $78,$7c
.endif

; ----------------------------------------------------------------------------------
.segment "STK"                  ; $0160-, not cleared/overwritten by the game
        ; SHADOW+ISIZE: the shadow's PlayerSize, 0, PlayerStatus
        .byte 1, 0, 0
; 0 = Mario is the live player (vars are live), 1 = Luigi
Live:   .byte 0
.if .defined(NES) && MODE
Dead:   .byte 0                 ; 1 = one brother sits out (Boot clears it)
.endif

.segment "STKC"
TwoPass:
        ldx #NTIMER             ; the shadow player's timers must tick
@tm:    lda SHADOW+ITIMER-1,x
        beq :+                  ; a timer at zero stays at zero
        dec SHADOW+ITIMER-1,x
:       dex
        bne @tm
        jsr Pass1               ; pass 1: the player code runs for the live player
        lda GameEngineSubroutine ; the player's current action state
        cmp #$08
.if MODE
        bcc @rev                ; below 8: a scripted sequence
        bne @other              ; 9/A/B/C
        lda Dead                ; state 8: normal play
        beq @swap               ; both brothers are in
        jmp Solo                ; one sits out: no second pass
@rev:   jmp Revive
@other:
        ; B (a brother dies) is treated like 9/A/C: only he moves. The other waits and cannot be hurt.
.else
        bcs :+                  ; 8 or above: not a scripted sequence
        ; V=1: copy live vars to shadow copy, except size/status
        bit @rts
        ; states below 8: the shadow becomes a copy of the live player
        jmp Clone
:       beq @swap               ; state 8: normal play
        cmp #$0B
        beq @swap               ; B: both players lose the level and a life
.endif
        ; 9/A/C (grow/shrink/fire flower): only affects the player who touched the
        ; item. The shadow character will wait. Everything else in the level is
        ; frozen.
.if DUALDRAW
        jsr Exchange            ; still draw the shadow/waiting player
        jsr DrawOther
        jmp Exchange            ; exchange back, so the same player stays live
.else
        rts
.endif
@swap:
        ; GameEngine records the previous A state for the pass-2 player only
        jsr SavePrevA
.if DUALDRAW
        jsr DrawOther
.endif
        jsr Exchange            ; live and shadow variables change places
        jsr OtherLive           ; toggle Live and swap the controller bytes
        ; pass 2: the player code runs for the other player and returns into
        ; GameCoreRoutine
        jmp RunPass
; the address of an RTS opcode ($60). Bit 6 is set, so BIT on it sets V.
@rts = SwapPads_rts

; Make the other player live: toggle Live, then swap the controllers
OtherLive:
        lda Live
        eor #$01
        sta Live
SwapPads:
        lda SavedJoypad1Bits    ; exchange the two saved controller bytes
        ldy SavedJoypad2Bits
        sty SavedJoypad1Bits
        sta SavedJoypad2Bits
SwapPads_rts:
        rts

.segment "TITLE"
; low address bytes of the zero-page variables, in shadow order
ZpTab:  .byte <PreviousA_B_Buttons, <Player_State, <PlayerFacingDir, <Player_MovingDir
        .byte <Player_X_Speed, <Player_PageLoc
        .byte <Player_X_Position, <Player_Y_Speed, <Player_Y_HighPos, <Player_Y_Position

; exchange n adjacent variables at base with the shadow bytes at sh
.macro SWAPRUN base, sh, n
        .local lp, st
        ldx #n-1
lp:     ldy base,x              ; Y = live value
        lda sh,x                ; A = shadow value
        bvs st                  ; In clone mode skip the write to live memory.
        sta base,x              ; live = shadow value
st:     tya
        sta sh,x                ; shadow = former live value
        dex
        bpl lp
.endmacro
.macro SWAPTAB tab, page, sh, n ; n variables listed in table tab
        .local lp, st
        ldx #n-1
lp:     ldy tab,x               ; Y = low address byte of the variable
        lda a:page,y
        pha                     ; save the live value
        lda sh,x
        bvs st                  ; In clone mode skip the write to live memory.
        sta a:page,y
st:     pla
        sta sh,x                ; shadow = former live value
        dex
        bpl lp
.endmacro

.ifdef NES
; The cartridge build has room: one copy of the code for each variable (about 650 cycles instead of 1,300).
.macro EACH what                ; every variable that a clone copies
        .repeat 10, i
        what .ident(.sprintf("ZV%d", i)), SHADOW+IZP+i
        .endrepeat
        .repeat 7, i
        what .ident(.sprintf("PV%d", i)), SHADOW+IP4+i
        .endrepeat
        .repeat 15, i
        what Player_XSpeedAbsolute+i, SHADOW+IP7+i
        .endrepeat
        .repeat 5, i
        what PlayerAnimTimer+i, SHADOW+ITIMER+i
        .endrepeat
.endmacro
.macro SWAP1 live, sh
        lda live
        ldy sh
        sty live
        sta sh
.endmacro
.macro COPY1 live, sh
        lda live
        sta sh
.endmacro
ZV0 = PreviousA_B_Buttons       ; the same order as ZpTab and P4Tab
ZV1 = Player_State
ZV2 = PlayerFacingDir
ZV3 = Player_MovingDir
ZV4 = Player_X_Speed
ZV5 = Player_PageLoc
ZV6 = Player_X_Position
ZV7 = Player_Y_Speed
ZV8 = Player_Y_HighPos
ZV9 = Player_Y_Position
PV0 = SprObject_X_MoveForce
PV1 = Player_YMF_Dummy
PV2 = Player_Y_MoveForce
PV3 = MaximumLeftSpeed
PV4 = MaximumRightSpeed
PV5 = Player_CollisionBits
PV6 = Platform_X_Scroll
Exchange:
        EACH SWAP1
        SWAP1 CrouchingFlag, SHADOW+ICROUCH
        SWAP1 PlayerSize, SHADOW+ISIZE
        SWAP1 PlayerSize+1, SHADOW+ISIZE+1
        SWAP1 PlayerSize+2, SHADOW+ISIZE+2
        rts
Clone:  EACH COPY1
        rts
.else
Exchange:                       ; Swapping live and shadow requires ~1,300 cycles
        clv                     ; V=0 selects exchange
; V = 1 copies 37 bytes to SHADOW without changing the live player.
Clone:
        SWAPRUN Player_XSpeedAbsolute, SHADOW+IP7, 15
        SWAPRUN PlayerAnimTimer, SHADOW+ITIMER, 5
        SWAPTAB ZpTab, $0000, SHADOW+IZP, 10
        SWAPTAB P4Tab, P4Base, SHADOW+IP4, 7
        ; Skip crouch, size, scroll position and power status on a clone.
        bvs :+
        ldx CrouchingFlag       ; exchange CrouchingFlag
        lda SHADOW+ICROUCH
        sta CrouchingFlag
        stx SHADOW+ICROUCH
        ; exchange PlayerSize, Player_Pos_ForScroll and PlayerStatus
        ldx #2
@sz:    ldy PlayerSize,x
        lda SHADOW+ISIZE,x
        sta PlayerSize,x
        tya
        sta SHADOW+ISIZE,x
        dex
.ifdef SHAREPOS                 ; share Player_Pos_ForScroll for debug
        dex
.endif
        bpl @sz
:       rts
.endif

; Return the single-player result with carry set. The brothers share
; one turn, so no saved player needs to be brought back into play.
; Reuse the space following this two-byte stub.
.segment "P_TRANS"
        sec
        rts
.segment "TRANS"

; Return the effective lock in A, with Z set when scrolling is allowed.
; During play, stop the leader if the partner is within 24 pixels of
; the left edge. In states 4 and 5 the partner follows the leader.
; Let the screen catch up during the slide and the walk to the castle.
; Otherwise the right edge can push the player back onto the pole.
; Request 3 pixels per frame until the adjusted X falls below $70,
; then use the logic of the game's own scroll lock.
ScrollCheck:
        lda GameEngineSubroutine
        sec
        sbc #$04
        cmp #$02                ; carry clear if the state is 4 or 5
        bcc :+
        jmp ScrollNormal        ; any other state
; Start with the low byte of the live player's X coordinate.
:       lda Player_X_Position
        ; C = 0, so SBC computes screen X minus one.
        sbc ScreenLeft_X_Pos
        cmp #$70
        ; Use ScrollLock when the adjusted X is below $70.
        bcc @lock
        lda #$03                ; request a scroll of 3 px
        sta Player_X_Scroll
        lda #$00                ; A = 0 and Z set: scrolling is allowed
        rts
@lock:  lda ScrollLock
        rts

.segment "STKC"
ScrollNormal:
        lda SHADOW+IXPOS        ; the shadow player's X position
        sec
        sbc ScreenLeft_X_Pos    ; its distance from the left screen edge
        cmp #$18
        lda #$01                ; A = 1 and Z clear: locked
        bcc :+                  ; closer than 24 px: keep the lock
        lda ScrollLock          ; otherwise return the game's own lock value
:       rts

; ----------------------------------------------------------------------------------
; This function originally carried only the pass-2 (shadow) player. On a descending
; lift the other player could lose contact for a frame, which would prevent that
; player from jumping on that frame.
; Instead, with this patch, both players are checked before the frame ends.
;
; Pass1 calls GameRoutines first so the player's box is current.
; PlatLoop then scans the five enemy slots for large platforms.
; For each candidate, rebuild the platform box and run the game's
; collision test. If the player landed here, update the Y position.
; GameEngine still handles pass 2, so the platform itself need only
; move once per frame.
; Overwrites the "THANK YOU LUIGI!" text, which is never displayed
; CurrentPlayer is always considered to be Mario.
.segment "LUIGIMSG"
; ObjectOffset is left modified; no code reads it before setting it
Pass1:  jsr RunPass
        ; iterate through enemy slots 4 down to 0 then continue the second half of
        ; this routine in the PlatLoop location explained below.
        ldx #$04
        jmp PlatLoop

; The saved box describes the lift before its last move.
; Rebuild it at the current position before checking the player.
; Match the preparation in RunLargePlatform, including the
; relative coordinates used to form the box.
LiftCheck:
        jsr GetEnemyOffscreenBits
        ; Another object may have used the relative coordinates slot since the lift
        ; was last processed.
        jsr RelativeEnemyPosition
        jsr LargePlatformBoundBox
        jmp LargePlatformCollision

.segment "OLDSPR"               ; Occupies the former MoveSpritesOffscreen loop.
; On alternate checks the lift is one step ahead of the player.
; Leave LIFTSINK pixels of overlap to cover a 1-2 pixel descent.
; PositionPlayerOnVPlat resets Y to the surface on each contact,
; so the extra overlap cannot accumulate.
PosOnLift:
        jsr PositionPlayerOnVPlat
        .repeat LIFTSINK
        inc Player_Y_Position
        .endrepeat
        stx OtherLift           ; for HCarry
        rts

; Occupies the body of CheckPlayerName (the status-bar name swap), which is unused.
; rts returns to the caller of Pass1 due to the jump here, rather than to Pass1
; itself
.segment "CHKNAME"
PlatLoop:
        stx ObjectOffset
        lda Enemy_Flag,x
        beq @nx                 ; skip empty enemy slots
        lda Enemy_ID,x
        cmp #$24                ; object IDs $24-$2A are the large platforms
        bcc @nx
        cmp #$2B
        bcs @nx
        jsr LiftCheck                   ; returns with X = ObjectOffset
        txa
        ; Check: is the player standing on this platform?
        cmp PlatformCollisionFlag,x
        bne @nx
        ; position the player on the platform. rts returns to the caller of Pass1,
        ; not to Pass1 itself
        jmp PosOnLift
@nx:    dex
        bpl PlatLoop
        rts

.segment "P_CHKNAME"
        ; CheckPlayerName returns immediately, to preserve that call site
        rts

; A lift that moves sideways carries the player who is live when it moves, which is each brother only on
; every other frame. A lift does not move the same distance on every frame, so the two slid along it, in
; opposite directions. XMovingPlatform and RightPlatform load the collision flag through this routine: it
; moves the other brother by the same amount if he stands on this lift (found in his pass 1).
; $00 = this frame's movement. It is also his Platform_X_Scroll, which the camera follows in his next pass.
.segment "HCARRY"
HCarry: cpx OtherLift
        bne :++
        ldy #$00
        lda $00
        sta SHADOW+IP4+6
        bpl :+
        dey                     ; Y = the high byte: $00 or $FF
:       clc
        adc SHADOW+IXPOS
        sta SHADOW+IXPOS
        tya
        adc SHADOW+IXPOS-1      ; his Player_PageLoc
        sta SHADOW+IXPOS-1
        sec
        ror OtherLift           ; done for this frame
:       lda PlatformCollisionFlag,x
        rts
.segment "P_XMP"                ; XMovingPlatform and RightPlatform: "lda PlatformCollisionFlag,x"
        jsr HCarry
.segment "P_RPL"
        jsr HCarry

; The fire bars' hit test took the player's X from his first sprite, as drawn at the end of the last frame:
; that was the other brother. It used one brother's X with the other's Y. Use the live player's own X.
.segment "P_FBAR"               ; FirebarCollision: the operand of "lda Sprite_X_Position+4"
        .word Player_Rel_XPos

; "jsr DoNothing1" is redirected to DoNothing2, which is equivalent. This frees
; $72B4-$72B8.
.segment "P_DN1"
        .byte <DoNothing2

; Save the pass-1 player's A state before exchanging players.
; GameEngine saves the pass-2 player's buttons later in the frame.
; B has to wait until this player reaches the fireball routine.
; Saving B now would make a new press look like a held button
; when the routine first gets a chance to inspect it.
; These eight bytes replace the unused two-player TIME UP name.
.segment "TWOTU"
SavePrevA:
        asl PreviousA_B_Buttons ; Discard old A and move saved B into bit 7.
        lda A_B_Buttons
        asl                     ; Shift current A into carry.
        ror PreviousA_B_Buttons ; Insert current A and restore saved B to bit 6.
        rts

; LSR moves FrameCounter bit 0 into carry. The enemy routine
; skips odd frames and the hammer routine skips even frames.
; With alternating players each test would always miss one brother.
; Replace each LSR with a one-byte flag instruction so both tests
; run for the live player on every frame.
; PlayerEnemyCollision exits on BCS. Clear carry to fall through
; to the remaining enemy and power-up checks.
.segment "P_PEC"
        clc
; PlayerHammerCollision exits on BCC. Set carry to fall through
; to the remaining hammer checks.
.segment "P_PHC"
        sec

; PlayerStatus determines whether a new fireball can be thrown.
; A fireball already in flight must advance on both players' turns.
; Otherwise it moves at half speed and occupies its slot twice as long.
; Change only the branch displacement. The 6502 measures it from
; the instruction following BCC, at $9631 + 2.
.segment "P_FBALL"
        .byte ProcFireballs - (FBALL_BCC + 2)

; Luigi's colours. Luigi is drawn with sprite palette 1, the palette of the green enemies. Each area type loads
; that palette from one of four tables. Its three colours are replaced by Luigi's own from the original game
; ($30 white, $27 skin, $19 green; see PlayerColors), so he looks the same in every area. The enemies that
; used this palette are handled below and in the second stage. BowserPaletteData is left alone:
; Bowser stays green, and Luigi shows Bowser's colours while Bowser is on screen.
.macro LUIGICOLORS
        .byte $30, $27, $19
.endmacro
.segment "P_PALW"               ; WaterPaletteData, sprite palette 1
        LUIGICOLORS
.segment "P_PALG"               ; GroundPaletteData, sprite palette 1
        LUIGICOLORS
.segment "P_PALU"               ; UndergroundPaletteData, sprite palette 1
        LUIGICOLORS
.segment "P_PALC"               ; CastlePaletteData, sprite palette 1
        LUIGICOLORS

; Koopas and Cheep-Cheeps use the same tiles for their green (or grey) and red kinds, so their tiles cannot be
; redrawn for Luigi's palette. In EnemyAttributeData the green Koopa, both green Paratroopas and the grey
; Cheep-Cheep are given sprite palette 2 instead: they are drawn exactly like the red kinds. Only the colour changes.
.segment "P_ATRK"               ; EnemyAttributeData+$00: green Koopa
        .byte $02
.segment "P_ATRC"               ; EnemyAttributeData+$0A: grey Cheep-Cheep
        .byte $02
.segment "P_ATRP"               ; EnemyAttributeData+$0E..$10: green Paratroopa (jumping), red Paratroopa, green Paratroopa (flying)
        .byte $02, $02, $02

; PlayerAttr selects sprite palette 1 for Luigi (Live = 1).
.segment "TRANS"
PlayerAttr:
        lda Player_SprAttrib
        ; Set palette bit 0 for Luigi. Mario leaves it unchanged.
        ora Live
        rts

.if DUALDRAW
.segment "STKC"
; Draw pass 1 in the reserved entries before the exchange.
; Restore offset $04 for the normal draw in GameEngine.
DrawOther:
        ; point the player's sprite offset at the reserved slots
        lda #LUIGI_OAM
        sta Player_SprDataOffset
        jsr PlayerGfxHandler
        lda #$04                ; restore the normal offset
        sta Player_SprDataOffset
        rts
.endif

.assert SHADOW + ISIZE = $0160, error, "shadow size/status must sit in the uncleared stack area"

; ==================================================================================
; The second pass adds about 5,000 cycles. At the original peak of
; 27,900 cycles, only about 1,880 cycles remain before the next frame.
; Recover time in the scroll split, sprite clear and tile lookups.
; Write the 16-bit reload value at $4020-$4021. Bit 1 of $4022
; starts the timer. Read $4030 to acknowledge the interrupt.
FDS_TIMER   = $4020
; (The cartridge build has the same two interrupts from the MMC3's scanline counter; see MMC3 below.)
; The timer runs in repeat mode and can interrupt twice a frame: at the bottom of the status bar (the
; split), and 91 cycles into the next vertical blank. Normally the NMI routine restarts the timer before
; the second one. When the game logic overruns the frame, NMI is off and the second one does come: it
; resets the scroll for the status bar, which would otherwise be drawn shifted, with the playfield's
; scroll still set. The timer then gives the split again, 46 cycles later than usual (still in the blank
; line under the status bar). This covers one overrun frame; a second in a row is not handled.
; T_SPLIT: from the restart, or the blank interrupt, to the split. T_BLANK: from the split to the blank.
; Both share the low byte $C0, so the handlers write only the high byte.
T_SPLIT     = $16C0
T_BLANK     = $5DC0
.assert <T_SPLIT = $C0 && <T_BLANK = $C0, error, "the timer intervals share the low byte $C0"

; The NMI segment occupies $6087-$6186 inclusive, including P4Tab.
; Start the FDS timer before doing the standard frame updates.
; The IRQ changes the scroll below the status bar, saving about
; 1,600 cycles of polling for sprite 0 on a busy frame.
; The cartridge's interrupts come at the end of a scanline. Split: after line 30, so that the new scroll
; holds from line 32 (line 31, the last one of the status bar, is blank). Blank: after line 239, the last one.
M_SPLIT     = 31                ; scanlines from the one before the picture
M_BLANK     = 208               ; and on from the split
MMC3_SELECT  = $8000
MMC3_BANK    = $8001
MMC3_MIRROR  = $A000
MMC3_RAM     = $A001
MMC3_LATCH   = $C000
MMC3_RELOAD  = $C001
MMC3_IRQOFF  = $E000            ; also acknowledges the interrupt
MMC3_IRQON   = $E001
.segment "NMI"
.ifdef NES
Nmi:    sta MMC3_IRQOFF         ; the counter is set below, after the PPU's address has stopped changing
.else
Nmi:    lda #<T_SPLIT           ; low byte, $C0
        ; BIOS: the value $C0 here routes IRQs to the game's vector at $DFFE
        sta $0101
        sta FDS_TIMER           ; timer reload, low byte
        lda #>T_SPLIT
        sta FDS_TIMER+1         ; timer reload, high byte
        lda Sprite0HitDetectFlag ; 1 if this screen has a status bar
        jsr Arm                 ; start the timer, or leave it stopped
        ; Allow the timer IRQ during the NMI routine, now that the timer is set for this frame.
        ; A blank interrupt still pending from the last count is taken after the next instruction,
        ; before WaitSplit's operand is set, so it cannot leave that operand wrong.
        cli
.endif
        lda Sprite0HitDetectFlag
        ; Record a pending split only when the timer is armed.
        sta WaitSplit+1
        ; Snapshot the scroll before game logic updates it. The IRQ must use
        ; the value for the frame currently being drawn.
        lda HorizontalScroll
        sta SplitX+1            ; Patch the immediate operand of LDA at SplitX.
        lda Mirror_PPU_CTRL_REG1
        and #%01111111          ; disable NMI for the duration of the routine
        sta Mirror_PPU_CTRL_REG1
        sta SplitC+1            ; the PPU control value the split will apply
        and #%01111110          ; nametable 0 for the status bar
        sta PPU_CTRL_REG1
        lda Mirror_PPU_CTRL_REG2
        and #%11100110
        ; hide sprites and background while the screen is disabled
        ldy DisableScreenFlag
        bne :+
        lda Mirror_PPU_CTRL_REG2
        ora #%00011110
:       sta Mirror_PPU_CTRL_REG2
        and #%11100111
        sta PPU_CTRL_REG2
        ldx PPU_STATUS          ; reset the PPU address latch
        lda #$00
        jsr InitScroll
        sta PPU_SPR_ADDR
        lda #$02
        sta SPR_DMA             ; copy the sprite table at $0200 to the PPU
        ldx VRAM_Buffer_AddrCtrl ; select this frame's VRAM update buffer
        lda VRAM_AddrTable_Low,x
        sta $00
        lda VRAM_AddrTable_High,x
        sta $01
        jsr UpdateScreen        ; write it to the PPU
        ldx #$00                ; clear the buffer that was written
        lda VRAM_Buffer_AddrCtrl
        cmp #$06
        bne :+
        ldx #$40                ; second buffer
:       lda #$00
        sta VRAM_Buffer1_Offset,x
        sta VRAM_Buffer1,x
        sta VRAM_Buffer_AddrCtrl
        lda Mirror_PPU_CTRL_REG2
        sta PPU_CTRL_REG2       ; restore the display settings
.ifdef NES
        ; The counter counts rises of PPU address bit 12. Leave the bit high until the picture starts, or the
        ; first line would count twice (on hardware and in exact emulators only).
        lda #$10
        sta PPU_ADDRESS
        lda #$00
        sta PPU_ADDRESS
        jsr InitScroll          ; and the scroll is 0 again
        lda #M_SPLIT
        sta MMC3_LATCH
        sta MMC3_RELOAD
        lda #$00
        sta IrqKind+1           ; the next interrupt is the split
        lda Sprite0HitDetectFlag ; 1 if this screen has a status bar
        beq :+
        sta MMC3_IRQON
:       cli
.endif
        jsr SoundEngine
        jsr ReadJoypads
        jsr PauseRoutine
        jsr UpdateTopScore
        lda GamePauseStatus
        lsr
        ; paused: timers and the frame counter do not advance
        bcs @rnd
        lda TimerControl
        beq @dec
        dec TimerControl
        bne @nodec
@dec:   ldx #$14                ; decrement the 21 frame timers
        dec IntervalTimerControl
        bpl @lp
        lda #$14
        sta IntervalTimerControl
        ldx #$23                ; every 21st frame, the interval timers as well
@lp:    lda Timers,x
        beq :+
        dec Timers,x
:       dex
        bpl @lp
@nodec: inc FrameCounter
@rnd:   lda PseudoRandomBitReg  ; advance the pseudo-random shift register
        eor PseudoRandomBitReg+1
        and #%00000010
        cmp #$02                ; carry = the new bit
        ldx #$F9                ; rotate it through all 7 bytes
@ror:   ror PseudoRandomBitReg+7-$100,x
        inx
        bne @ror
        lda Sprite0HitDetectFlag
        beq @nosplit            ; no status bar: set the scroll now
        lda GamePauseStatus
        lsr
        bcs WaitSplit           ; paused: wait for the split
        ; clear the sprite table and advance the sprite shuffle
        jsr ClearSprites
        jsr SpriteShuffler
        jmp @run
@nosplit:
        jsr Split
@run:   lda GamePauseStatus
        lsr
        bcs WaitSplit
        jsr OperModeExecutionTree ; the game logic for this frame
WaitSplit:
        ; The IRQ clears this operand once the playfield scroll is set.
        lda #$00
        bne WaitSplit           ; wait for the IRQ
        ; No read of PPU_STATUS here. If the logic ended in the first 91 cycles of the blank, NMI
        ; starts late, after the RTI. Later than that, the blank interrupt has read PPU_STATUS and
        ; WaitSplit has waited for the split, so no NMI starts and the nametable bit below is right.
        lda SplitC+1
        ora #%10000000          ; enable NMI again
        sta SplitC+1            ; a split that comes after this point must leave NMI on
        sta PPU_CTRL_REG1
        rti

.ifndef NES
.segment "STKC"
; A = Sprite0HitDetectFlag. 3 starts the timer in repeat mode; 0 leaves it stopped.
Arm:    asl
        ora Sprite0HitDetectFlag
        ldx #>T_BLANK
        sta FDS_TIMER+2         ; the counter loads T_SPLIT
        stx FDS_TIMER+1         ; and after the split it reloads with T_BLANK
        rts

; These bytes replace "PUSH BUTTON B" / "TO SELECT A WORLD", the last two lines of the ending.
; World select still works; the two lines are no longer shown (see P_WSMSG).
.segment "WSMSG"
Irq:    pha
        lda $4030               ; acknowledge the timer IRQ
        bit PPU_STATUS          ; bit 7: in vertical blank
        bmi @blank
        jsr Split               ; apply the scroll for the playfield
        ; Mark the split complete by clearing WaitSplit's operand (1 -> 0).
        lsr WaitSplit+1
        lda #>T_SPLIT           ; the interval after the blank interrupt
        sta FDS_TIMER+1
        bne @out
@blank: lda #%00010000          ; the game logic is still running and NMI is off:
        sta PPU_CTRL_REG1       ; nametable 0 and no scroll for the status bar
        lda #$00
        sta PPU_SCROLL_REG      ; (the latch is reset by the next read of PPU_STATUS)
        inc WaitSplit+1         ; the NMI routine must not end before this frame's split
@out:   pla
        rti
.else
; ---- Cartridge: MMC3 ------------------------------------------------------------------------------
.segment "WSMSG"
Irq:    pha
IrqKind: lda #$00               ; operand: 0 = split, 1 = blank
        bne @blank
        jsr Split               ; apply the scroll for the playfield
        lsr WaitSplit+1         ; the split is done (1 -> 0)
        lda #M_BLANK
        inc IrqKind+1
        bne @out
@blank: lda PPU_STATUS          ; the game logic is still running, NMI is off and the picture has just ended:
        lda SplitC+1            ; nametable 0 and no scroll for the status bar
        and #%11111110
        sta PPU_CTRL_REG1
        lda #$00
        sta PPU_SCROLL_REG
        sta PPU_SCROLL_REG
        sta IrqKind+1
        inc WaitSplit+1         ; the NMI routine must not end before this frame's split
        lda #M_SPLIT
@out:   sta MMC3_LATCH          ; the counter loads it on the next scanline
        sta MMC3_IRQOFF
        sta MMC3_IRQON
        pla
        rti

; The board's registers are unknown at power-on, except that the last 8 KB of the program are at $E000.
; Tile ROM: 8 KB of tiles, then the code for $6000.
.segment "RESET"
Reset:  sei
        lda #$C0
        sta $4017               ; no interrupts from the sound chip
        ldx #$07
:       stx MMC3_SELECT
        lda Banks,x
        sta MMC3_BANK
        dex
        bpl :-
        lda #$80
        sta MMC3_RAM            ; RAM at $6000 on
        sta MMC3_IRQOFF
        asl                     ; 0
        sta MMC3_MIRROR         ; vertical mirroring, as on the original board
        jmp $8000               ; Start
Banks:  .byte 0, 2, 4, 5, 6, 7, 0, 1
; Start's "jsr MoveAllSpritesOffscreen" calls Boot: the first use of the new code.
.segment "P_BOOT"
        .word Boot
.segment "BOOT"
Boot:   lda #$08                ; the code's 4 KB in place of the first tiles
        jsr @map
        lda #$00
        sta PPU_ADDRESS
        sta PPU_ADDRESS         ; PPU address $0000
        tay
        sta $00
        lda #$60
        sta $01
        ldx #$10                ; 16 pages
        lda PPU_DATA            ; the first read returns a stale byte
:       lda PPU_DATA
        sta ($00),y
        iny
        bne :-
        inc $01
        dex
        bne :-
        stx $01
        inx                     ; the shadow's PlayerSize, 0, PlayerStatus; Live; Dead
        stx SHADOW+ISIZE
        dex
        stx SHADOW+ISIZE+1
        stx SHADOW+ISIZE+2
        stx Live
.if MODE
        stx Dead
.endif
        txa
        jsr @map                ; the tiles again
        jmp ClearSprites
@map:   ldx #$00                ; two 2 KB banks at PPU $0000 and $0800
        stx MMC3_SELECT
        sta MMC3_BANK
        inx
        stx MMC3_SELECT
        ora #$02
        sta MMC3_BANK
        rts
.segment "P_RESV"
        .word Nmi, Reset, Irq
.endif
; The address table's low bytes for the two messages: both now point at the $00 that ends the
; message before them, so nothing is written to the screen.
.segment "P_WSMSG"
        .byte $E3, $E3
; FlagBalls_Residual is an area object routine that no level uses (10 bytes).
.segment "FLAGB"
; the page-4 variables and what a lift adds to the scroll, in shadow order: offsets from P4Base
P4Base = Platform_X_Scroll      ; $03A1
P4Tab:  .byte SprObject_X_MoveForce-P4Base, Player_YMF_Dummy-P4Base, Player_Y_MoveForce-P4Base
        .byte MaximumLeftSpeed-P4Base, MaximumRightSpeed-P4Base, Player_CollisionBits-P4Base, 0
OtherLift: .byte $FF            ; the lift that the pass-1 player stands on ($80 and up: none). See HCarry
.ifndef NES
.segment "P_IRQV"
        .word Irq               ; the IRQ vector at $DFFE
.endif
; MoveAllSpritesOffscreen now jumps to the faster routine
.segment "P_CLRALL"
        jmp ClearSprites

.segment "TITLE"
Split:  lda PPU_STATUS          ; reset the PPU address latch
SplitX: lda #$00                ; operand written by Nmi: horizontal scroll
        sta PPU_SCROLL_REG
        lda #$00                ; VerticalScroll is always 0
        sta PPU_SCROLL_REG
SplitC: lda #$00                ; operand written by Nmi: PPU control value
        sta PPU_CTRL_REG1
        rts

; Moves all 64 sprites off screen, four per iteration: about 500 cycles, previously
; about 1,000 (cartridge: 260). Sprite 0 is included because the split no longer uses it.
ClearSprites:
.ifdef NES
        lda #$F8
        .repeat 64, i
        sta Sprite_Y_Position+4*i
        .endrepeat
        rts
.else
        lda #$F8                ; a Y position of $F8 is below the visible picture
        ldx #$3C
:       sta Sprite_Y_Position+$00,x
        sta Sprite_Y_Position+$40,x
        sta Sprite_Y_Position+$80,x
        sta Sprite_Y_Position+$C0,x
        dex
        dex
        dex
        dex
        bpl :-
        rts
.endif

; The title screen menu, rewritten without the attract demo and without the 1P/2P
; selection (co-op is always active). Start, A+Start (continue) and world select
; behave exactly as the original. The space saved holds the code above.
.segment "TITLEMENU"            ; must remain at $624B, the original entry point
GameMenu:
        lda SavedJoypad1Bits
        ora SavedJoypad2Bits    ; either controller may be used
        cmp #Start_Button
        beq @start
        cmp #A_Button+Start_Button
        beq @start
.if MODE = 0
        ; world select is available once the game has been beaten
        ldx WorldSelectEnableFlag
        beq @null
        cmp #B_Button
        bne @null
        lda SelectTimer         ; SelectTimer limits the repeat rate
        bne @null
        lda #$10
        sta SelectTimer
        ldx WorldSelectNumber   ; advance to the next world, modulo 8
        inx
        txa
        and #%00000111
        sta WorldSelectNumber
        jsr SetWorld          ; leaves X = 0
:       lda WSelectBufferTemplate,x ; queue the world number for display
        sta VRAM_Buffer1-1,x
        inx
        cpx #$06
        bmi :-
        ldy WorldNumber
        iny
        sty VRAM_Buffer1+3
.endif
@null:  lda #$00
        ; clear pad 1 so the title screen ignores other input
        sta SavedJoypad1Bits
        jmp GameCoreRoutine
; A was also held: continue in the last world reached
@start: asl
        bcc :+
        lda ContinueWorld
        jsr SetWorld
:       jsr LoadAreaPointer
        inc Hidden1UpFlag
        inc FetchNewGameTimerFlag
        inc OperMode            ; leave the title screen and start the game
        lda WorldSelectEnableFlag
        ; the second quest applies if the game has been beaten
        sta PrimaryHardMode
        lda #$00
        sta OperMode_Task
        ldx #$17                ; clear the score and coin display
:       sta ScoreAndCoinDisplay,x
        dex
        bpl :-
        rts
SetWorld:
        sta WorldNumber
        ldx #$00
        stx AreaNumber
        rts
.if MODE
; ---- One brother sits out (MODE 1 and 2) ----------------------------------------------------------
; Dead = 1 while one brother sits out. The other is the live player and TwoPass runs no second pass:
; each frame the shadow becomes a copy of him (Solo), as in the game's own sequences, so the screen
; scrolls for one player. When the two are back, the one who sat out appears where his brother stands.
; A scripted sequence (state below 8). A = the state.
Revive:
.if MODE = 1
        cmp #$05                ; medium: only the walk to the castle after the flagpole
        bne Solo
.endif
        lsr Dead                ; both are in again
Solo:   bit SwapPads_rts        ; V=1: copy the live player to the shadow, except size and status
        jmp Clone

; PlayerHole jumps here in place of "lda #$06 / sta GameEngineSubroutine" (lose a life): the live
; player has gone off the bottom of the screen, into a pit or at the end of the death jump, and the
; death tune has ended.
Died:   lsr Dead                ; (both are in again after a lost life)
        bcs @both               ; he was the last one: lose the life, and both start again
        inc Dead                ; he sits out
        jsr Exchange            ; his brother's variables come in
        jsr OtherLive           ; and his brother is the live player from here on
        lda #$00
        sta ScrollLock          ; PlayerHole locked the scroll
        sta DeathMusicLoaded
        lda #$08
        sta GameEngineSubroutine ; normal play (it was B after the death jump)
        jmp GetAreaMusic        ; the level's tune again
@both:  lda #$06
        sta GameEngineSubroutine
        rts
.segment "P_HOLE"               ; PlayerHole: "lda #$06 / sta GameEngineSubroutine"
        jmp Died
.ifndef NES
Dead:   .byte 0                 ; (the spare fourth byte, just before ExitCtrl's RTS)
.endif
.endif

; ---- Offscreen bits ----------------------------------------------------------------------------------
; GetOffScreenBitsSet works out which 8-pixel columns and rows of an object are off the screen, some 14
; times a frame at about 330 cycles. Almost always the answer is none: 75 cycles here. Same results.
; X = object, Y = where to store.
.ifdef NES
.segment "P_OFFB"
        jmp OffBits
.segment "P_OFFX"
        jmp OffX
.endif
.segment "OFFB"                 ; GetOffScreenBitsSet
OffBits:
        sty $04
        jsr OffX
        beq :+
        lsr
        lsr
        lsr
        lsr
:       sta $00                 ; low nybble: columns
        ldy SprObject_Y_HighPos,x
        dey
        bne OffHigh             ; above or below the screen
        lda SprObject_Y_Position,x
        cmp #$E0
        bcs OffLow              ; partly below it
OffNone: lda $00
OffStore:
        sta $00
        ldy $04
        sta SprObject_OffscrBits,y
        ldx ObjectOffset
        rts
; the bits for 1-8, 9-16, ... pixels off the left edge
        .byte $00               ; (for OffHigh)
LeftTab: .byte $80,$C0,$E0,$F0,$F8,$FC,$FE
; and by how much of the object's 56 pixels fits before the right edge
RightTab: .byte $7F,$3F,$1F,$0F,$07,$03,$01
.ifndef NES
        .res $36-(*-OffBits)    ; GetXOffscreenBits stays where it is ($D1FA)
.endif
; GetXOffscreenBits: X = object, returns A. Keeps X.
OffX:   lda SprObject_X_Position,x
        sec
        sbc ScreenLeft_X_Pos
        tay
        lda SprObject_PageLoc,x
        sbc ScreenLeft_PageLoc
        bne @side
        tya                     ; on the screen, Y pixels from the left edge
        beq @left               ; (right at the edge counts as 1-8 pixels off)
        cmp #200
        bcs @right
        lda #$00                ; all of it
        rts
@right: eor #$FF
        lsr
        lsr
        lsr
        tay
        lda RightTab,y
        rts
@side:  cmp #$FF
        bne @full
        tya
        cmp #201
        bcc @full
        eor #$FF
        adc #$00                ; carry is set: 1-55 pixels off the left edge
        lsr
        lsr
        lsr
@left:  tay
        lda LeftTab,y
        rts
@full:  lda #$FF
        rts
OffLow: eor #$FF                ; 0-31 pixels to the bottom
        lsr
        lsr
        lsr
        tay
        lda LowTab,y 
        bne OffBoth
OffHigh: iny
        bne OffAll
        lda SprObject_Y_Position,x ; one screen up: 0-31 pixels from the top?
        cmp #$E1
        bcc OffAll
        eor #$FF
        adc #$00                ; carry is set: 1-31
        lsr
        lsr
        lsr
        tay
        lda LeftTab-1,y         ; $00, $80, $C0, $E0
        .byte $2C               ; BIT: skip the next instruction
OffAll: lda #$F0
OffBoth: ora $00
        jmp OffStore
LowTab:  .byte $F0,$70,$30,$10

; DrawMushroomIcon: there is no 1P/2P selection, so no cursor is drawn
.segment "P_MUSH"
        .word SwapPads_rts

; BlockBufferCollision returns the tile at the selected point.
; Preserve the caller's results in $02-$07. Saving about 30 cycles
; per call saves roughly 540 cycles across 18 calls per frame.
.ifdef NES
.segment "P_BBC"
        jmp BbcFast
.endif
.segment "BBC"
BbcFast:
        ; save the caller's selector: zero requests the vertical result
        pha
        sty $04
        lda BlockBuffer_X_Adder,y
        clc
        adc SprObject_X_Position,x
        sta $05                 ; $05 = X coordinate of the test point
        lda SprObject_PageLoc,x
        adc #$00
        lsr                     ; carry = bit 0 of the page number
        lda $05
        ror                     ; the 9-bit X coordinate divided by 16
        lsr
        lsr
        ; A = column 0-31 across the two block buffers ($0500 and $05D0)
        lsr
        cmp #$10
        bcc :+
        ; C is set, so ADC #$BF adds $C0 for the second buffer.
        adc #$BF
:       sta $06
        lda #$05
        sta $07                 ; ($06) now points to the column
        lda SprObject_Y_Position,x
        clc
        adc BlockBuffer_Y_Adder,y
        ; Y coordinate of the test point, rounded down to a tile
        and #%11110000
        sec
        ; the block buffer starts 32 px below the top of the screen
        sbc #$20
        sta $02
        tay
        lda ($06),y             ; the tile
        sta $03
        ldy $04
        pla
        bne :+
        lda SprObject_Y_Position,x
        ; BIT absolute consumes the two-byte LDA as its operand.
        .byte $2C
:       lda SprObject_X_Position,x
        jmp BbcEnd
; Occupies ResidualMiscObjectCode, which is never called.
.segment "BBCX"
BbcEnd: and #%00001111          ; $04 = position within the tile
        sta $04
        lda $03                 ; A = the tile
        rts

; A mistaken turn moves both screen edges and the live player back
; four pages. Apply the same offset to the shadow player to keep
; the distance between the brothers unchanged.
.segment "LOOPBACK"
        jsr PartnerBack         ; move the shadow player back four pages
        lda Player_PageLoc
        sec
        sbc #$04
        sta Player_PageLoc
        lda CurrentPageLoc
        sec
        sbc #$04
        sta CurrentPageLoc
        ; both screen edges (KillAllEnemies reloads X afterwards)
        ldx #$01
:       lda ScreenLeft_PageLoc,x
        sec
        sbc #$04
        sta ScreenLeft_PageLoc,x
        dex
        bpl :-
        nop                     ; pads the patch to the size of the original code
; These eight bytes replace the unused two-player GAME OVER name.
.segment "TWOGO"
; Each pass starts with BowserGfxFlag clear. With two passes in a frame the game can queue a background
; column and its attribute bytes in the same frame. Together they run past the end of VRAM_Buffer2 into
; Bowser's variables, and a nonzero BowserGfxFlag makes EnemyGfxHandler draw every enemy from Bowser's
; tiles. Bowser's own code sets and clears the flag inside one pass, so clearing it here costs him nothing.
RunPass:
        lda #$00
        sta BowserGfxFlag
        jmp GameRoutines

.segment "TITLE"
PartnerBack:
        lda SHADOW+IZP+5        ; the shadow player's Player_PageLoc
        sec
        sbc #$04
        sta SHADOW+IZP+5
        rts
.assert ScreenRight_PageLoc = ScreenLeft_PageLoc + 1, error

; VictoryMode advances just one player. Reuse that walk for both.
; Offset the second draw and switch palettes for the partner.
.if DUALDRAW
.segment "TITLE"
VictoryDraw:
.if MODE = 1
        lsr Dead                ; the castle is cleared: both are in again
.endif
        jsr PlayerGfxHandler    ; draw the live player
        lda Player_Rel_XPos
        ; shift the relative X position for the second drawing
        sbc #$16
        sta Player_Rel_XPos
        ; Toggle Live and swap inputs for the partner's draw.
        jsr OtherLive
        jsr DrawOther
        ; Restore Live and both input bytes before returning.
        jmp OtherLive
; AutoPlayer: the target of "jmp PlayerGfxHandler" becomes VictoryDraw
.segment "P_VDRAW"
        .word VictoryDraw
.endif

