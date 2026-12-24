; ============================================================================
; Skydive_v48.ahk - Single-file desktop agent for Windows
; AutoHotkey v1.1.33+ | Uses Windows components; Web mode needs Microsoft Edge
;
; Features:
;   - Draggable floating orb (idle / thinking / acting), starts top-center
;   - Virtual cursor overlay while acting
;   - Ctrl+Space frosted command pill; /settings opens a frosted settings modal
;     (saved to %TEMP%\SkydiveAHK\settings.ini, includes Reset defaults)
;   - API mode (editable model and key, vision) or Web mode (ChatGPT in a hidden
;     Edge window over CDP; text only)
;   - Execute as you type: partial typing is sent after 5 words (max 8); never
;     while the text contains "/"
;   - Empty pill auto-hides after 4s, including when paused by clicking elsewhere
;   - Perception: UI Automation tree + diff, OCR for gaps; commands RS (read
;     screen) and RSV (vision)
;   - Vision: optional approximate live stream (up to 5 frames, 1-10 FPS),
;     200-1000px capture width, coordinate grid and element badges
;   - click / dclick / rclick / hover 'label': match a target by its label from
;     a fresh scan at run time
;   - Actions: click, drag, scroll, type, keys, hold, mouse look, open, focus,
;     clipboard, hidden PowerShell
;   - On-screen reply cards and callouts
;   - Fast mode (off by default)
;
; Hotkeys:
;   Ctrl+Space / Ctrl+Shift+Space  show/hide the command pill
;   Enter / Ctrl+Enter             send;  Shift+Enter: new line
;   F12, or Esc twice within 1s    stop the running task (Esc x2: pill closed)
;   Ctrl+Alt+B                     show/hide the Edge browser window
; ============================================================================

#Requires AutoHotkey v1.1.33+
#NoEnv
#SingleInstance Force
#InstallMouseHook
#InstallKeybdHook   ; physical-input detection
#Persistent
#MaxThreads 255
#MaxThreadsBuffer On   ; never discard keystroke callbacks
SendMode Event   ; SendInput drops our keyboard hook mid-send: user typing leaked into other apps
SetBatchLines -1
SetWinDelay -1
SetControlDelay -1
SetKeyDelay -1
SetMouseDelay -1
ListLines Off
#KeyHistory 0
if (!DllCall("SetProcessDpiAwarenessContext", "Ptr", -4, "Ptr"))
    DllCall("shcore\SetProcessDpiAwareness", "Int", 2)
Process, Priority, , AboveNormal
SetTitleMatchMode, 2
SetWorkingDir %A_ScriptDir%
CoordMode, Mouse, Screen
CoordMode, ToolTip, Screen
DetectHiddenWindows, On


; ------------------------------- Globals ------------------------------------
global AI_URL             := "https://chatgpt.com"
global CDP_PORT           := 9222
global EDGE_PROFILE_DIR   := A_AppData . "\SkydiveAHK\EdgeProfile"
global EDGE_PID           := 0
global API_KEY := ""   ; Never commit API credentials; configure locally in Settings.
global API_MODEL := "qwen/qwen3.8-27b"
global API_VISION_MODEL := "qwen/qwen3.8-27b"
global API_BASE_URL       := "https://api.groq.com/openai/v1"
global g_WebViewMode := true
global g_Paused := false, g_Partial := false, g_Queue := [], g_Buf := "", g_Hook := "", g_AgentBusy := false, g_Goal := "", g_KeyTick := 0, g_Hold := false, g_PartialInFlight := false
global g_VoiceOn := false, g_VoiceLevel := 0.0, hVoice := 0
global g_CaretOn := true
global g_EditBatchPaint := false
global g_SelAll := false, g_Undo := "", g_SentGoal := "", g_SentLen := 0
global g_Ghost := "", g_GhostT := 0, g_GhostW := 0
global g_Loading := true, g_ScrCache := "", g_UserSwitchTick := 0, g_SentTick := 0
global g_LoadedTick := 0
global FAST_MODE := false   ; true = fewest round trips and shortest replies (both API and webview paths)
global g_ChatHistory := []
global EDGE_HWND          := 0
global EDGE_VISIBLE       := false

global g_pToken           := 0
global g_AgentState       := "idle"       ; idle | thinking | acting
global g_Running          := false
global g_Abort            := false
global g_TargetHwnd       := 0
global g_FocusGraceUntil  := 0   ; while A_TickCount is below this, app switches are expected (open, close, focus)
global g_CmdOpen          := false
global g_StreamActive := false, g_StreamDone := false, g_StreamText := "", g_StreamMode := ""
global g_StreamW := 0.0, g_StreamH := 0.0, g_StreamTW := 0, g_StreamTH := 0, g_StreamR := 200.0, g_StreamTR := 200, g_StreamLastEff := -1
global g_StreamPadL := 14, g_StreamTextY := 0, g_StreamTextW := 0, g_StreamTextH := 0
global g_BallScale := 0.0, g_BallColorBlend := 0.0, g_BallX := 0.0, g_BallY := 0.0, g_BallTargetX := 0.0, g_BallTargetY := 0.0
global g_BallDoneScale := 1.0, g_BallGone := false, g_BallExited := false, g_BallExitTick := 0, g_StreamDoneTick := 0, g_StreamLast := 0, g_StreamShowTick := 0
global g_BallAppearTick := 0, g_ToastPadR := 0
global g_StreamFadeIn := false, g_StreamDur := 0, g_StreamHidePending := false, g_StreamForce := false
global g_CmdClear := false, g_CmdShownTick := 0, g_CmdWasActive := false, g_CmdLostSince := 0
global g_PulsePhase       := 0
global g_ToastHideTick    := 0
global g_ShowDots         := false
global g_DotPhase         := 0
global g_LastBytes        := 0
global g_LastMs           := 0
global g_TotalBytes       := 0
global g_StepCount        := 0
global g_NoChangeStreak   := 0
global g_PrevUITree       := ""
global g_LastReturnedReply := ""
global g_SessionReady     := false
global g_RulesSent        := false   ; rules/usage already sent in the current ChatGPT chat
global g_MsgSinceRules    := 0       ; messages sent since (and including) the last rules message
global OCR_PID := 0
global PS_PID := 0
global g_PsVisible := false   ; true = ps commands are typed into a visible PowerShell window
global g_hWs := 0, g_hConn := 0, g_hSess := 0, g_WsUrl := "", g_CdpId := 0
global g_LastDoChain      := ""
global g_PsOut            := ""
global g_PsBlock          := ""   ; PowerShell code block from the current reply
global g_LastPsBlock      := ""
global g_SameChainCount   := 0
global g_LastScreenSig    := ""
global g_LastOcrSent      := ""
global g_ModelScreenBlock := "", g_ScreenThisTurn := false
global g_LastVisSig       := ""
global g_UIA_Map          := {}
global g_CursorX          := 0
global g_CursorY          := 0
global g_CursorVisible    := false
global g_CursorAlpha      := 255
global g_RealCursorHidden := false
global g_ExpMouseX := 0, g_ExpMouseY := 0, g_DragBusy := false
global g_SysCursorSwapped := false, g_BlankCursor := 0
global g_MouseWatchLastX := "", g_MouseWatchLastY := ""
global g_CursorFree := false, g_FreeX := 0, g_FreeY := 0   ; between chains the user may use the mouse
global g_OrbDragX         := 0
global g_OrbDragY         := 0
global g_OrbDownSX := 0, g_OrbDownSY := 0, g_OrbStartX := 0, g_OrbStartY := 0
global g_OrbDragging := false, g_OrbSnap := false, g_SnapFX := 0, g_SnapFY := 0, g_SnapTX := 0, g_SnapTY := 0, g_SnapT0 := 0
global g_OrbMoved         := false
global g_OrbX             := 0
global g_OrbY             := 0
global g_OrbSize          := 104
global escLast := 0
global g_OrbHdc := 0, g_OrbBmp := 0, g_OrbG := 0, g_LastOrbFrame := 0
global g_ToastHdc := 0, g_ToastBmp := 0, g_ToastObm := 0
global g_ToastTX := 0, g_ToastTY := 0, g_ToastW := 0, g_ToastH := 0
global g_ToastHover := false, g_ToastPausedRemain := 0
global g_ToastSnapFX := 0, g_ToastSnapFY := 0, g_ToastSnapTX := 0, g_ToastSnapTY := 0, g_ToastFreezeLast := 0
global g_CursorLabel      := ""
global g_VisSX := 0, g_VisSY := 0, g_VisSW := 0, g_VisSH := 0, g_VisDW := 1, g_VisDH := 1, g_VisTargets := {}, g_VisSummary := ""

; Layered GUI HWNDs
global hOrb               := 0
global hToast             := 0
global hCmdBg             := 0
global g_CmdBgHdc := 0, g_CmdBgBmp := 0, g_CmdX := 0, g_CmdY := 0, g_CmdW := 136, g_CmdH := 44
global g_TkLastState := "idle", g_TkBoostUntil := 0
global g_OrbHover := false, g_OrbPress := false, g_OrbClickTick := 0, g_OrbPressUntil := 0
global g_CmdAlpha := 0, g_CmdFadeFrom := 0, g_CmdFadeTo := 0, g_CmdFadeStart := 0, g_CmdFadeDur := 0
global hCmd               := 0
global hCmdEdit           := 0
global hCursor            := 0
global hRipple            := 0
global g_MoveOmega := 34   ; cursor spring speed (raised for click 'label')
global g_CursorStretch := 0, g_CursorDirX := 1.0, g_CursorDirY := 0.0, g_CursorClickTick := 0
global g_RippleX := 0, g_RippleY := 0, g_RippleStart := 0, g_RippleDouble := false

; UIA COM singletons
global g_pUIA             := 0
global g_pWalker          := 0
global g_pUCache          := 0
global g_pUCond           := 0
global g_SrTurnedOn       := false

; Init GDI+
g_pToken := Gdip_Startup()
if (!g_pToken) {
    MsgBox, 16, SkydiveAHK, Failed to initialize GDI+. Exiting.
    ExitApp
}
OnExit("App_Cleanup")

; Ask Chromium/Electron/Java/etc. apps to expose their full UI tree (they stay empty until a screen reader is detected)
srOn := 0
DllCall("SystemParametersInfo", "UInt", 0x46, "UInt", 0, "UIntP", srOn, "UInt", 0)   ; SPI_GETSCREENREADER
if (!srOn) {
    DllCall("SystemParametersInfo", "UInt", 0x47, "UInt", 1, "Ptr", 0, "UInt", 0)    ; SPI_SETSCREENREADER on, no broadcast
    g_SrTurnedOn := true
}

; Tray menu
Menu, Tray, NoStandard
Menu, Tray, Tip, SkydiveAHK - Ctrl+Space to summon
Menu, Tray, Add, Open Command Pill (Ctrl+Space), Menu_ToggleCmd
Menu, Tray, Add, Show/Hide AI Mode Browser (Ctrl+Alt+B), Menu_ToggleBrowser
Menu, Tray, Add, Set API Key..., Menu_SetApiKey
Menu, Tray, Add, Stop Current Task (F12), Menu_Stop, P100   ; outrank UI_Tick (priority 1), or AHK drops the click
Menu, Tray, Add, Reset Session (clear chat history), Menu_ResetSession, P100   ; or UI_Tick drops the click
Menu, Tray, Add
Menu, Tray, Add, Exit, Menu_Exit, P100   ; outrank UI_Tick (priority 1), or AHK drops the click

; Create overlays
UI_InitOrb()
UI_InitToast()
UI_InitCursor()
UI_InitCmdBar()
SetTimer, UI_Prewarm, -150   ; deferred so the first frames paint before the heavy first-use work

; Start animation timer (smooth pulse + auto-hide toast)
DllCall("winmm\timeBeginPeriod", "UInt", 1)
SetTimer, UI_Tick, 16, 1
SetTimer, Mouse_Watch, 60
SetTimer, Cmd_Backdrop, 100

; Mouse message hook for draggable orb
OnMessage(0x0201, "OnOrbLButtonDown")
OnMessage(0x0203, "OnOrbLButtonDown")   ; WM_LBUTTONDBLCLK: rapid 2nd click counts as a normal press
OnMessage(0x0202, "OnOrbLButtonUp")
OnMessage(0x0021, "OnOrbMouseActivate")   ; WM_MOUSEACTIVATE: never let an orb click steal/lose focus

; Warm up invisible Edge WebView asynchronously after 600ms
SetTimer, WebView_WarmUp, -200
SetTimer, Screen_Prefetch, 1500

; Single-instance: newest run writes its stamp; any older run sees the mismatch and exits
g_InstanceStamp := A_Now . A_MSec
g_LockFile := A_Temp . "\SkydiveAHK.instance"
FileDelete, %g_LockFile%
FileAppend, %g_InstanceStamp%, %g_LockFile%
SetTimer, Instance_Check, 1000

; Initial concise greeting
; Silent elegant launch
return

Mouse_Watch:
    ; remember when the USER last did something that switches windows (agent input is not physical)
    if (GetKeyState("LButton", "P") || GetKeyState("RButton", "P") || GetKeyState("LWin", "P") || (GetKeyState("Alt", "P") && GetKeyState("Tab", "P")))
        g_UserSwitchTick := A_TickCount
    ; chain finished and the user moved the mouse: bring the real cursor back (virtual one stays)
    if (g_Running && g_CursorFree && g_SysCursorSwapped) {
        MouseGetPos, mwX, mwY
        if (Abs(mwX - g_FreeX) > 3 || Abs(mwY - g_FreeY) > 3) {
            Cursor_RestoreReal()
            g_RealCursorHidden := false
        }
    }
    ; safety net: when no task is running, the virtual cursor must be gone
    if (!g_Running && (g_CursorVisible || g_RealCursorHidden || g_SysCursorSwapped)) {
        UI_HideCursor()
        return
    }
    ; the virtual cursor is separate from the real one: mouse movement never interrupts a task.
    ; Pause only when the user switches to another app while the agent works in its target app.
    if (!g_Running || g_AgentState != "acting")
        return
    act := WinExist("A")
    if (!act || Skydive_IsOwn(act))
        return
    if (A_TickCount < g_FocusGraceUntil || !g_TargetHwnd || !WinExist("ahk_id " . g_TargetHwnd)) {
        g_TargetHwnd := act   ; the agent opened, closed or switched apps: the new app is the target
        return
    }
    if (act != g_TargetHwnd) {
        if (A_TickCount - g_UserSwitchTick < 1500)
            Agent_Stop("Paused: you switched to another window")
        else
            g_TargetHwnd := act   ; popup, dialog or tooltip caused by the agent: follow it
    }
return

; Windows owned by Skydive (never count as a window switch)
; dark text selection for the pill's edit box only (system colours stay untouched)
EditSel_Hook(h) {
    global g_EditOldProc
    cb := RegisterCallback("EditSel_Proc", "F", 4)
    g_EditOldProc := DllCall(A_PtrSize = 8 ? "SetWindowLongPtrW" : "SetWindowLongW", "Ptr", h, "Int", -4, "Ptr", cb, "Ptr")
}

EditSel_Proc(hwnd, msg, wParam, lParam) {
    global g_EditOldProc, g_CaretOn
    if (msg = 0x0113 && wParam = 77) {   ; caret blink
        g_CaretOn := !g_CaretOn
        Chat_Redraw()
        return 0
    }
    if (msg = 0x0201 || msg = 0x0203) {
        DllCall("SetFocus", "Ptr", hwnd)
        return 0
    }
    if (msg = 0x0202 || msg = 0x007B || (msg = 0x0200 && (wParam & 1)))
        return 0
    res := DllCall("CallWindowProcW", "Ptr", g_EditOldProc, "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
    if (DllCall("GetFocus", "Ptr") = hwnd)
        DllCall("DestroyCaret")
    if (msg = 0x0007) {
        g_CaretOn := true
        DllCall("SetTimer", "Ptr", hwnd, "Ptr", 77, "UInt", 530, "Ptr", 0)
        Chat_Redraw()
    } else if (msg = 0x0008) {
        DllCall("KillTimer", "Ptr", hwnd, "Ptr", 77)
        Chat_Redraw()
    }
    return res
}

EditSel_Draw(hwnd) {
    global g_SelAll, g_Paused, g_CaretOn
    VarSetCapacity(ps, 128, 0)
    hdc := DllCall("BeginPaint", "Ptr", hwnd, "Ptr", &ps, "Ptr")
    VarSetCapacity(rc, 16, 0)
    DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &rc)
    br := DllCall("CreateSolidBrush", "UInt", 0xFCFAF8, "Ptr")   ; BGR of #F8FAFC (keyed transparent)
    DllCall("FillRect", "Ptr", hdc, "Ptr", &rc, "Ptr", br)
    DllCall("DeleteObject", "Ptr", br)
    len := DllCall("GetWindowTextLengthW", "Ptr", hwnd)
    s := 0, e := (g_SelAll && !g_Paused) ? len : 0
    VarSetCapacity(txt, (len + 1) * 2, 0)
    DllCall("GetWindowTextW", "Ptr", hwnd, "Ptr", &txt, "Int", len + 1)
    font := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
    old := DllCall("SelectObject", "Ptr", hdc, "Ptr", font, "Ptr")
    first := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00CE, "Ptr", 0, "Ptr", 0)
    count := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00BA, "Ptr", 0, "Ptr", 0)
    Loop, % count - first {
        start := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00BB, "Ptr", first + A_Index - 1, "Ptr", 0)
        n := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00C1, "Ptr", start, "Ptr", 0)
        stop := start + n
        from := Min(Max(s, start), stop), to := Min(Max(e, start), stop)
        EditSel_Run(hwnd, hdc, &txt, start, from, false)
        EditSel_Run(hwnd, hdc, &txt, from, to, true)
        EditSel_Run(hwnd, hdc, &txt, to, stop, false)
    }
    if (g_CaretOn && !g_SelAll && !g_Paused && DllCall("GetFocus", "Ptr") = hwnd) {
        VarSetCapacity(sz, 8, 0)
        DllCall("GetTextExtentPoint32W", "Ptr", hdc, "WStr", "A", "Int", 1, "Ptr", &sz)
        lh := NumGet(sz, 4, "Int"), cx := 1, cy := 0
        if (len) {
            lastLine := Max(0, count - 1)
            start := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00BB, "Ptr", lastLine, "Ptr", 0)
            cy := (lastLine - first) * lh
            if (start < len) {
                DllCall("GetTextExtentPoint32W", "Ptr", hdc, "Ptr", &txt + start * 2, "Int", len - start, "Ptr", &sz)
                cx := NumGet(sz, 0, "Int")
            }
        }
        DllCall("PatBlt", "Ptr", hdc, "Int", cx, "Int", cy, "Int", 1, "Int", lh, "UInt", 0x42)   ; BLACKNESS
    }
    DllCall("SelectObject", "Ptr", hdc, "Ptr", old)
    DllCall("EndPaint", "Ptr", hwnd, "Ptr", &ps)
}

EditSel_Run(hwnd, hdc, pTxt, from, to, selected) {
    if (from >= to)
        return
    lineIdx := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00C9, "Ptr", from, "Ptr", 0)   ; EM_LINEFROMCHAR
    lineStart := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00BB, "Ptr", lineIdx, "Ptr", 0)
    first := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00CE, "Ptr", 0, "Ptr", 0)
    VarSetCapacity(sz, 8, 0)
    DllCall("GetTextExtentPoint32W", "Ptr", hdc, "WStr", "A", "Int", 1, "Ptr", &sz)
    lh := NumGet(sz, 4, "Int")
    rx := 0
    if (from > lineStart) {
        DllCall("GetTextExtentPoint32W", "Ptr", hdc, "Ptr", pTxt + lineStart * 2, "Int", from - lineStart, "Ptr", &sz)
        rx := NumGet(sz, 0, "Int")
    }
    ry := (lineIdx - first) * lh
    DllCall("SetTextColor", "Ptr", hdc, "UInt", selected ? 0xFFFFFF : 0x37291F)   ; BGR of #1F2937
    DllCall("SetBkColor", "Ptr", hdc, "UInt", selected ? 0x2A2727 : 0xFCFAF8)
    DllCall("ExtTextOutW", "Ptr", hdc, "Int", rx, "Int", ry, "UInt", 0, "Ptr", 0, "Ptr", pTxt + from * 2, "UInt", to - from, "Ptr", 0)
}

Skydive_IsOwn(h) {
    global hOrb, hToast, hCmd, hCmdBg, hCursor, hRipple, EDGE_HWND, hVoice
    return (h = hVoice || h = hOrb || h = hToast || h = hCmd || h = hCmdBg || h = hCursor || h = hRipple || h = EDGE_HWND)
}
UI_InitCmdBar() {
    global hCmdBg, hCmd, hCmdEdit, CmdInput, g_CmdW, g_CmdH, g_CmdMorphDur, g_AutoFlush
    g_AutoFlush := true
    g_CmdW := 136, g_CmdH := 42, g_CmdMorphDur := 0

    ; frosted-white capsule (drawn in GDI+)
    Gui, CmdBg:New, +AlwaysOnTop -Caption +ToolWindow +E0x80000 +E0x08000000 +HwndhCmdBg
    Gui, CmdBg:Show, w136 h42 Hide

    ; text field: transparent key colour so the capsule shows through
    Gui, Cmd:New, +AlwaysOnTop -Caption +ToolWindow +OwnerCmdBg +E0x08000000 +HwndhCmd
    Gui, Cmd:Color, F8FAFC, F8FAFC
    Gui, Cmd:Font, s11.5 c1F2937, Segoe UI
    Gui, Cmd:Add, Edit, x18 y9 w100 h24 -E0x200 -VScroll Multi ReadOnly +0x100 BackgroundF8FAFC vCmdInput HwndhCmdEdit,
    DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x00D3, "Ptr", 1, "Ptr", 0)   ; EM_SETMARGINS: zero left margin so caret sits flush at x=18
    Gui, Cmd:Show, w136 h42 Hide
    WinSet, Transparent, 0, ahk_id %hCmd%
    UI_CmdLayout(136, 42, false)
    EditSel_Hook(hCmdEdit)
    UI_ExcludeFromCapture(hCmdBg)
    SetTimer, UI_SyncPillCapture, 100
    Settings_Load()
}

Instance_Check:
    FileRead, curStamp, %g_LockFile%
    if (curStamp != "" && curStamp != g_InstanceStamp)
        ExitApp
return

Menu_ResetSession:
    if (g_Running)
        Agent_Stop("Stopped", true)
    g_ChatHistory := []
    g_RulesSent := false
    g_MsgSinceRules := 0
    g_LastDoChain := ""
    g_LastPsBlock := ""
    g_SameChainCount := 0
    g_LastScreenSig := ""
    g_LastVisSig := ""
    g_PrevUITree := ""
    g_LastReturnedReply := ""
    g_VisRetryNote := ""
    g_LastOcrSent := ""
    if (g_WebViewMode || API_KEY = "") {
        ; WebView path: start a fresh ChatGPT chat so the old context is dropped
        wsNew := WebView_EnsureRunning()
        if (wsNew != "")
            g_SessionReady := WebView_NewChat(wsNew)
        else
            g_SessionReady := false
    }
    UI_ShowToast((g_WebViewMode && !g_SessionReady) ? "Could not start a new chat" : "Session reset", 2000, "idle")
return

; ============================== HOTKEYS =====================================
^Space::
    UI_ToggleCmdBar()
return

^+Space::
    UI_ToggleCmdBar()
return

^!b::
    WebView_ToggleVisible()
return

F12::
    Agent_Stop("Stopped (F12)")
return

; Web view: X / Alt+F4 / Ctrl+W hide it instead of closing, so the chat survives.
; Must stay above the ~LButton variants to take precedence.
#If (WebView_OverClose())
LButton::WebView_ToggleVisible()
#If (EDGE_VISIBLE && WinActive("ahk_id " . EDGE_HWND))
!F4::
^w::
^+w::
^F4::
    WebView_ToggleVisible()
return
#If

#If (g_CmdOpen)
~LButton::
~RButton::
    if (GetKeyState(SubStr(A_ThisHotkey, 2), "P"))   ; physical clicks only, not the agent's
        Chat_Click()
return
#If

#If (g_CmdOpen && !g_Paused)
^Enter::
    Chat_Flush()
return
#If

; Ctrl shortcuts as real hotkeys: InputHook does not reliably report them
#If (g_CmdOpen && !g_Paused)
$^a::Chat_OnChar("", Chr(1))
$^c::Chat_OnChar("", Chr(3))
$^v::Chat_OnChar("", Chr(22))
$^x::Chat_OnChar("", Chr(24))
$^z::Chat_OnChar("", Chr(26))
$*Backspace::Chat_OnChar("", Chr(GetKeyState("Ctrl", "P") ? 127 : 8))
#If

#If (g_Running && !g_CmdOpen)
Esc::
    if (escLast && A_TickCount - escLast <= 1000) {
        escLast := 0
        Agent_Stop("Stopped (Esc x2)")
    } else {
        escLast := A_TickCount
        KeyWait, Esc   ; auto-repeat must not count as the 2nd press
    }
return
#If

UI_CmdInputChanged:
    UI_CmdResize()
return

; ============================== TRAY MENU ===================================
Menu_ToggleCmd:
    UI_ToggleCmdBar()
return

Menu_ToggleBrowser:
    WebView_ToggleVisible()
return

Menu_SetApiKey:
    InputBox, newKey, API Key, Paste your API key (this session only). Clear it to use the ChatGPT browser instead., , 480, 170, , , , , %API_KEY%
    if (ErrorLevel)
        return
    API_KEY := Trim(newKey)
    g_ChatHistory := []
    UI_ShowToast(API_KEY != "" ? "API key updated" : "API key cleared: using ChatGPT browser", 3000, "idle")
return

Menu_Stop:
    Agent_Stop("Stopped")
return


Menu_Exit:
    ExitApp
return

; ============================== CLEANUP =====================================
App_Cleanup() {
    global g_pToken, g_pWalker, g_pUIA, EDGE_HWND, OCR_PID, PS_PID, g_pUCache, g_pUCond, g_SrTurnedOn, g_RealCursorHidden
    SetTimer, UI_Tick, Off
    Voice_Stop()
    if (g_RealCursorHidden)
        Cursor_RestoreReal()   ; never leave the real cursor hidden
    if (PS_PID)
        Process, Close, %PS_PID%
    if (g_SrTurnedOn)
        DllCall("SystemParametersInfo", "UInt", 0x47, "UInt", 0, "Ptr", 0, "UInt", 2)   ; restore screen-reader flag
    if (g_pUCache) {
        ObjRelease(g_pUCache)
        g_pUCache := 0
    }
    if (g_pUCond) {
        ObjRelease(g_pUCond)
        g_pUCond := 0
    }
    if (OCR_PID)
        Process, Close, %OCR_PID%
    if (EDGE_HWND && WinExist("ahk_id " . EDGE_HWND))
        WinClose, ahk_id %EDGE_HWND%
    if (g_pWalker) {
        ObjRelease(g_pWalker)
        g_pWalker := 0
    }
    if (g_pUIA) {
        ObjRelease(g_pUIA)
        g_pUIA := 0
    }
    if (g_pToken) {
        Gdip_Shutdown(g_pToken)
        g_pToken := 0
    }
}

; ============================================================================
; 1. SKYDIVE-STYLE FLOATING UI (GDI+ ANTI-ALIASED LAYERED WINDOWS)
; ============================================================================

UI_InitOrb() {
    global hOrb, g_OrbX, g_OrbY, g_OrbSize
    g_OrbX := Round((A_ScreenWidth - g_OrbSize) / 2)
    g_OrbY := 2
    Gui, Orb:New, +AlwaysOnTop -Caption +ToolWindow +E0x80000 +E0x08000000 +HwndhOrb
    Gui, Orb:Show, x%g_OrbX% y%g_OrbY% w%g_OrbSize% h%g_OrbSize% NA
    UI_RenderOrb()
}

UI_RenderOrb() {
    global hOrb, g_OrbX, g_OrbY, g_OrbSize, g_AgentState, g_OrbHdc, g_OrbBmp, g_OrbG
    global g_OrbHover, g_OrbPress, g_OrbClickTick, g_OrbPressUntil, g_CursorVisible, g_VoiceOn, g_VoiceLevel, g_Running
    static vl := 0.0
    static lastFr := 0, lastState := "", lastClick := 0, popStart := 0, inRender := false
    static hv := 0.0, pr := 0.0, wTh := 0.0, wAct := 0.0, rot := 0.0, bPh := 0.0, mPh := 0.0, iPh := 0.0, sx := 1.0, sv := 0.0, sw := 0.0, cGhost := 0.0
    static lastHov := -1, lastPrs := -1, lastCurVis := -1
    if (inRender)
        return
    now := A_TickCount
    animating := (Abs(pr - ((g_OrbPress || now < g_OrbPressUntil) ? 1.0 : 0.0)) > 0.01) || (Abs(hv - (g_OrbHover ? 1.0 : 0.0)) > 0.01) || (Abs(cGhost - (g_CursorVisible ? 1.0 : 0.0)) > 0.01)
    if (g_AgentState = lastState && g_OrbClickTick = lastClick && g_OrbHover = lastHov && g_OrbPress = lastPrs && g_CursorVisible = lastCurVis && !animating && (now - lastFr) < 14 && lastFr > 0)
        return
    lastHov := g_OrbHover, lastPrs := g_OrbPress, lastCurVis := g_CursorVisible
    inRender := true
    s := g_OrbSize
    if (!g_OrbHdc) {
        g_OrbBmp := CreateDIBSection(s, s)
        g_OrbHdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        DllCall("SelectObject", "Ptr", g_OrbHdc, "Ptr", g_OrbBmp)
        pgNew := 0
        Gdip_GraphicsFromHDC(g_OrbHdc, pgNew)
        Gdip_SetSmoothingMode(pgNew, 4)
        g_OrbG := pgNew
    }
    pG := g_OrbG
    st := g_AgentState
    fdt := (lastFr > 0) ? (now - lastFr) / 1000.0 : 0.016
    if (fdt > 0.05 || fdt < 0)
        fdt := 0.016
    lastFr := now
    lastState := st
    if (g_OrbClickTick != lastClick) {
        lastClick := g_OrbClickTick, popStart := now
        sv -= 1.6   ; spring kick on click only
    }
    k := 1 - Exp(-fdt * 8)
    wTh += ((st = "thinking") - wTh) * k
    wAct += ((st = "acting") - wAct) * k
    hv += ((g_OrbHover ? 1.0 : 0.0) - hv) * (1 - Exp(-fdt * 12))
    cGhost += ((g_CursorVisible ? 1.0 : 0.0) - cGhost) * (1 - Exp(-fdt * 14))
    lvT := (g_VoiceOn && !g_Running) ? g_VoiceLevel : 0.0
    vl += (lvT - vl) * (1 - Exp(-fdt * (lvT > vl ? 22 : 8)))   ; fast attack, soft release
    ; hold the press shrink for a minimum time so a fast click still visibly squashes the orb
    if (g_OrbPress)
        g_OrbPressUntil := now + 90
    prTarget := (g_OrbPress || now < g_OrbPressUntil) ? 1.0 : 0.0
    pr += (prTarget - pr) * (1 - Exp(-fdt * 24))
    rot := (wTh + wAct > 0.05) ? Mod(rot + fdt * 0.35 * (wTh + wAct), 1.0471976) : rot * (1 - k)   ; slow puff rotation while working
    if (g_VoiceOn && !g_Running)
        rot := 0.0   ; listening: outer cloud never spins
    bPh += fdt * (1.6 + 2.4 * (wTh + wAct))
    mPh += fdt * (1.2 + 3.0 * (wTh + wAct))
    sv += (-196 * (sx - 1) - 28 * sv) * fdt   ; critically damped spring (omega 14)
    sx += sv * fdt
    iPh += fdt * 6.2831853 / 3.5   ; 3.5s idle cycle
    sw += fdt * (0.5 + 2.6 * (wTh + wAct) + 5.0 * vl)   ; internal swirl
    idle := (g_VoiceOn && !g_Running) ? 0 : Max(0, 1 - wTh - wAct)   ; busy states share one motion
    cx := s / 2.0, cy := s / 2.0   ; no vertical bob; breathing and swirl only
    R := 37.0 * sx * (1 + 0.02 * Sin(iPh) * idle) * (1 + 0.05 * hv) * (1 - 0.08 * pr)   ; breathing only in idle; hover grows 5%, press shrinks 8%

    Gdip_GraphicsClear(pG, 0x00000000)

    ; 6 round puffs (union of circles), gentle sway
    n := 180, step := 1.0471976
    turn := -1.79 + rot   ; outer puffs rotate; pointer stays fixed
    VarSetCapacity(pts, n * 8, 0)
    Loop, %n% {
        a := (A_Index - 1) * 6.2831853 / n
        d := Mod(a - turn, step)
        d := (d < 0) ? d + step : d
        d := (d > step / 2) ? step - d : d
        lobe := 0.5 * Cos(d) + Sqrt(0.25 - 0.25 * Sin(d) ** 2)
        rr := R * lobe
        NumPut(cx + rr * Cos(a), pts, (A_Index - 1) * 8, "Float")
        NumPut(cy + rr * Sin(a), pts, (A_Index - 1) * 8 + 4, "Float")
    }
    ; faint drop shadow
    Loop, 6 {
        br := Gdip_BrushCreateSolid(0x0A002A6A)
        gr := R * 0.82 + A_Index * 1.4
        Gdip_FillEllipse(pG, br, cx - gr, cy + 4 + A_Index * 0.4 - gr, gr * 2, gr * 2)
        Gdip_DeleteBrush(br)
    }
    path := 0, br := 0
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", path)
    DllCall("gdiplus\GdipAddPathPolygon", "Ptr", path, "Ptr", &pts, "Int", n)
    DllCall("gdiplus\GdipCreatePathGradientFromPath", "Ptr", path, "Ptr*", br)
    VarSetCapacity(col, 20, 0), VarSetCapacity(pos, 20, 0)
    cols := [0xE6C8EAFF, 0xFFD8F5FF, 0xFFA6E4FC, 0xFF67C4F8, 0xFF4C9EF2]
    for i, p in [0.0, 0.08, 0.2, 0.46, 1.0] {
        NumPut(cols[i], col, (i - 1) * 4, "UInt")
        NumPut(p, pos, (i - 1) * 4, "Float")
    }
    DllCall("gdiplus\GdipSetPathGradientPresetBlend", "Ptr", br, "Ptr", &col, "Ptr", &pos, "Int", 5)
    ; Clip paths have hard (jagged) edges. So paint the cloud slightly oversized on an offscreen layer,
    ; then stamp it onto the orb through one anti-aliased FillPath of the true outline.
    static layer := 0, layerG := 0
    if (!layer) {
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", s, "Int", s, "Int", 0, "Int", 0xE200B, "Ptr", 0, "Ptr*", layer)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", layer, "Ptr*", layerG)
        Gdip_SetSmoothingMode(layerG, 4)
    }
    finalG := pG, pG := layerG
    Gdip_GraphicsClear(pG, 0x00000000)
    DllCall("gdiplus\GdipTranslateWorldTransform", "Ptr", pG, "Float", -cx * 0.06, "Float", -cy * 0.06, "Int", 0)
    DllCall("gdiplus\GdipScaleWorldTransform", "Ptr", pG, "Float", 1.06, "Float", 1.06, "Int", 0)
    under := Gdip_BrushCreateSolid(0xFF4C9EF2)   ; the gradient's edge colour
    DllCall("gdiplus\GdipFillPath", "Ptr", pG, "Ptr", under, "Ptr", path)
    Gdip_DeleteBrush(under)
    DllCall("gdiplus\GdipSetClipPath", "Ptr", pG, "Ptr", path, "Int", 0)   ; oversized clip
    DllCall("gdiplus\GdipResetWorldTransform", "Ptr", pG)
    DllCall("gdiplus\GdipFillPath", "Ptr", pG, "Ptr", br, "Ptr", path)
    Gdip_DeleteBrush(br)

    ; drifting light pockets, clipped to the cloud; orbit tightens while thinking
    ; pale left, cyan top-right, violet-blue bottom
    for i, c in [[0x90D8F8FF, -0.48, -0.12, 0.52], [0xD062DCF8, 0.18, -0.34, 0.74], [0xC03A64E2, 0.06, 0.34, 0.66]] {
        a := sw * (1 + 0.23 * i) + i * 2.1
        d := R * (0.04 + 0.1 * wTh + 0.22 * vl), br2 := R * c[4] * (1 + 0.06 * Sin(sw * 1.7 + i) + 0.65 * vl)
        bx := cx + c[2] * R * (1 - 0.4 * wTh) + d * Cos(a), by := cy + c[3] * R * (1 - 0.4 * wTh) + d * Sin(a)
        blob := 0, bb := 0, cnt := 1
        DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", blob)
        DllCall("gdiplus\GdipAddPathEllipse", "Ptr", blob, "Float", bx - br2, "Float", by - br2, "Float", br2 * 2, "Float", br2 * 2)
        DllCall("gdiplus\GdipCreatePathGradientFromPath", "Ptr", blob, "Ptr*", bb)
        DllCall("gdiplus\GdipSetPathGradientCenterColor", "Ptr", bb, "UInt", c[1])
        DllCall("gdiplus\GdipSetPathGradientSurroundColorsWithCount", "Ptr", bb, "UInt*", c[1] & 0xFFFFFF, "Int*", cnt)
        DllCall("gdiplus\GdipFillPath", "Ptr", pG, "Ptr", bb, "Ptr", blob)
        Gdip_DeleteBrush(bb)
        DllCall("gdiplus\GdipDeletePath", "Ptr", blob)
    }
    ; listening shimmer: soft glints drift inside the glass, brighter with the voice
    if (g_VoiceOn && !g_Running) {
        Loop, 3 {
            n := A_Index
            ph := sw * (1.3 + 0.4 * n) + n * 2.1
            sx := cx + R * 0.48 * Cos(ph), sy := cy + R * 0.42 * Sin(ph * 0.8 + n)
            a2 := Round((7 + 26 * vl) * (0.65 + 0.35 * Sin(ph * 2.7)))
            br := Gdip_BrushCreateSolid((a2 << 24) | 0xFFFFFF)
            Loop, 5 {
                gr := R * (0.34 - 0.052 * A_Index)
                Gdip_FillEllipse(pG, br, sx - gr, sy - gr, gr * 2, gr * 2)
            }
            Gdip_DeleteBrush(br)
        }
    }
    ; glass rim: soft stacked strokes (clipped to the cloud), bright crest, thin blue edge
    Loop, 12 {
        k2 := A_Index - 1
        c := k2 < 10 ? ((10 + 2 * k2) << 24) | 0xFFFFFF : (k2 = 10 ? 0x80FFFFFF : 0xA06CAAE0)
        pn := Gdip_CreatePen(c, k2 < 10 ? 12 - k2 * 0.9 : (k2 = 10 ? 3 : 1.1))
        DllCall("gdiplus\GdipDrawPath", "Ptr", pG, "Ptr", pn, "Ptr", path)
        Gdip_DeletePen(pn)
    }
    ; richer blue-violet pool below the pointer
    Orb_Soft(pG, cx + 0.04 * R, cy + 0.42 * R, 0.46 * R, 0x4A4EDC, 0.55)
    ; inner edge of the glass: the outline repeated at 83% size
    DllCall("gdiplus\GdipTranslateWorldTransform", "Ptr", pG, "Float", cx * 0.17, "Float", cy * 0.17, "Int", 0)
    DllCall("gdiplus\GdipScaleWorldTransform", "Ptr", pG, "Float", 0.83, "Float", 0.83, "Int", 0)
    pn := Gdip_CreatePen(0x2EFFFFFF, 2.2)
    DllCall("gdiplus\GdipDrawPath", "Ptr", pG, "Ptr", pn, "Ptr", path)
    Gdip_DeletePen(pn)
    DllCall("gdiplus\GdipResetWorldTransform", "Ptr", pG)
    ; puff creases (soft blue shade) and uneven rim light (brightest lower-left, fixed on screen)
    Loop, 6 {
        an := turn + (A_Index - 1) * 1.0471976
        cr := an + 0.5235988
        Orb_Soft(pG, cx + 0.82 * R * Cos(cr), cy + 0.82 * R * Sin(cr), 0.22 * R, 0x4A98E8, 0.24)
        li := 0.55 + 0.45 * Cos(an - 2.4)
        Loop, 5 {
            da := an + (A_Index - 3) * 0.1
            Orb_Soft(pG, cx + 0.95 * R * Cos(da), cy + 0.95 * R * Sin(da), 0.11 * R, 0xFFFFFF, 0.1 + 0.32 * li)
        }
        Loop, 17 {   ; sharp glossy streak that follows each puff's edge
            j := A_Index - 9, d := j * 0.055, da := an + d
            q := 0.955 * R * (0.5 * Cos(d) + Sqrt(0.25 - 0.25 * Sin(d) ** 2))
            Orb_Soft(pG, cx + q * Cos(da), cy + q * Sin(da), 0.055 * R, 0xFFFFFF, (0.3 + 0.65 * li) * (1 - Abs(j) / 9))
        }
    }
    DllCall("gdiplus\GdipResetClip", "Ptr", pG)
    pG := finalG, tex := 0
    DllCall("gdiplus\GdipCreateTexture", "Ptr", layer, "Int", 4, "Ptr*", tex)   ; 4 = clamp
    DllCall("gdiplus\GdipFillPath", "Ptr", pG, "Ptr", tex, "Ptr", path)
    Gdip_DeleteBrush(tex)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)

    ; rounded navy pointer (composited as a single layer so stroke + fill never overlap when ghosted)
    static ptrHdc := 0, ptrBmp := 0, ptrG := 0
    if (!ptrHdc) {
        ptrBmp := CreateDIBSection(s, s)
        ptrHdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        DllCall("SelectObject", "Ptr", ptrHdc, "Ptr", ptrBmp)
        Gdip_GraphicsFromHDC(ptrHdc, ptrG)
        Gdip_SetSmoothingMode(ptrG, 4)
    }
    Gdip_GraphicsClear(ptrG, 0x00000000)
    gx := cx, gy := cy
    g := R
    VarSetCapacity(tri, 32, 0)
    for i, v in [-0.21, -0.21, 0.23, -0.05, 0.01, 0.02, -0.06, 0.26]   ; corner, tip, notch, tail
        NumPut((Mod(i, 2) ? gx : gy) + v * g, tri, (i - 1) * 4, "Float")
    path := 0, br := 0, pn := 0
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", path)
    DllCall("gdiplus\GdipAddPathPolygon", "Ptr", path, "Ptr", &tri, "Int", 4)
    VarSetCapacity(p1, 8, 0), VarSetCapacity(p2, 8, 0)
    NumPut(gx, p1, 0, "Float"), NumPut(gy - 0.4 * g, p1, 4, "Float")
    NumPut(gx, p2, 0, "Float"), NumPut(gy + 0.45 * g, p2, 4, "Float")
    DllCall("gdiplus\GdipCreateLineBrush", "Ptr", &p1, "Ptr", &p2, "UInt", 0xFF07506E, "UInt", 0xFF04005C, "Int", 3, "Ptr*", br)
    DllCall("gdiplus\GdipCreatePen2", "Ptr", br, "Float", 0.3 * g, "Int", 2, "Ptr*", pn)
    DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", pn, "Int", 2)
    DllCall("gdiplus\GdipDrawPath", "Ptr", ptrG, "Ptr", pn, "Ptr", path)
    DllCall("gdiplus\GdipFillPath", "Ptr", ptrG, "Ptr", br, "Ptr", path)
    Gdip_DeletePen(pn)
    Gdip_DeleteBrush(br)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    pA := Round(255 * (1.0 - cGhost * 0.72))
    DllCall("msimg32\AlphaBlend", "Ptr", g_OrbHdc, "Int", 0, "Int", 0, "Int", s, "Int", s
        , "Ptr", ptrHdc, "Int", 0, "Int", 0, "Int", s, "Int", s, "UInt", (pA << 16) | 0x01000000)

    UpdateLayeredWindow(hOrb, g_OrbHdc, g_OrbX, g_OrbY, s, s)
    inRender := false
}

; round soft spot: stacked discs approximate a linear falloff
Orb_Soft(pG, x, y, rad, rgb, alpha) {
    br := Gdip_BrushCreateSolid((Round(alpha * 51) << 24) | rgb)
    Loop, 5 {
        r := rad * A_Index / 5
        Gdip_FillEllipse(pG, br, x - r, y - r, r * 2, r * 2)
    }
    Gdip_DeleteBrush(br)
}

UI_RenderOrbOld() {
    global hOrb, g_OrbX, g_OrbY, g_OrbSize, g_AgentState, g_PulsePhase
    s := g_OrbSize
    ss := s * 2   ; 2x supersampled canvas for crisp vector-like edges

    pSS := 0
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", ss, "Int", ss, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", pSS)
    pG := 0
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pSS, "Ptr*", pG)
    Gdip_SetSmoothingMode(pG, 4)
    Gdip_GraphicsClear(pG, 0x00000000)

    pulse := (Sin(g_PulsePhase) + 1.0) * 0.5   ; 0..1
    bob   := 0

    if (g_AgentState = "thinking") {
        ringAlpha := Round(145 + pulse * 110)
        ringColor := (ringAlpha << 24) | 0x38BDF8
        haloColor := (Round(42 + pulse * 58) << 24) | 0x38BDF8
    } else if (g_AgentState = "acting") {
        ringAlpha := Round(170 + pulse * 85)
        ringColor := (ringAlpha << 24) | 0x34D399
        haloColor := (Round(50 + pulse * 62) << 24) | 0x8B5CF6
    } else {
        ringColor := 0xCC94A3B8
        haloColor := 0x2E38BDF8
    }

    pad := 11
    pHalo := Gdip_BrushCreateSolid(haloColor)
    Gdip_FillEllipse(pG, pHalo, 4, 4, ss - 8, ss - 8)
    Gdip_DeleteBrush(pHalo)

    pBody := Gdip_BrushCreateSolid(0xEE0D1424)
    Gdip_FillEllipse(pG, pBody, pad, pad, ss - pad * 2, ss - pad * 2)
    Gdip_DeleteBrush(pBody)

    pPen := Gdip_CreatePen(ringColor, g_AgentState = "idle" ? 3.2 : 4.8)
    Gdip_DrawEllipse(pG, pPen, pad, pad, ss - pad * 2, ss - pad * 2)
    Gdip_DeletePen(pPen)

    ; Skydive sky-blue cloud glyph (2x coordinates)
    cx := ss / 2, cy := ss / 2 + bob
    pCloud := Gdip_BrushCreateSolid(0xFF38BDF8)
    Gdip_FillEllipse(pG, pCloud, cx - 24, cy - 12, 26, 26)
    Gdip_FillEllipse(pG, pCloud, cx - 10, cy - 20, 28, 28)
    Gdip_FillEllipse(pG, pCloud, cx + 2,  cy - 10, 22, 22)
    Gdip_FillRoundedRectangle(pG, pCloud, cx - 18, cy + 2, 36, 14, 6)
    Gdip_DeleteBrush(pCloud)

    ; Razor-sharp black cursor accent
    pDark := Gdip_BrushCreateSolid(0xFF070A12)
    Gdip_FillTriangle(pG, pDark, cx + 4, cy + 2, cx + 24, cy + 16, cx + 10, cy + 26)
    Gdip_DeleteBrush(pDark)
    pEdge := Gdip_CreatePen(0xFFFFFFFF, 2.2)
    Gdip_DrawTriangle(pG, pEdge, cx + 4, cy + 2, cx + 24, cy + 16, cx + 10, cy + 26)
    Gdip_DeletePen(pEdge)

    ; HighQualityBicubic downsample to crisp final DIB
    hbm := CreateDIBSection(s, s)
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    obm := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
    Gdip_GraphicsFromHDC(hdc, pOut)
    Gdip_SetSmoothingMode(pOut, 4)
    DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", pOut, "Int", 7)
    Gdip_GraphicsClear(pOut, 0x00000000)
    DllCall("gdiplus\GdipDrawImageRectRect", "Ptr", pOut, "Ptr", pSS
          , "Float", 0, "Float", 0, "Float", s, "Float", s
          , "Float", 0, "Float", 0, "Float", ss, "Float", ss, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)

    UpdateLayeredWindow(hOrb, hdc, g_OrbX, g_OrbY, s, s)
    Gdip_DeleteGraphics(pOut)
    Gdip_DeleteGraphics(pG)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", pSS)
    DllCall("SelectObject", "Ptr", hdc, "Ptr", obm)
    DllCall("DeleteObject", "Ptr", hbm)
    DllCall("DeleteDC", "Ptr", hdc)
}

OnOrbMouseActivate(wParam, lParam, msg, hwnd) {
    ; WM_MOUSEACTIVATE: clicking the orb must not change focus (the input pill keeps it),
    ; so the click is delivered to the orb instead of being swallowed by the deactivation.
    global hOrb
    if (hwnd = hOrb)
        return 3   ; MA_NOACTIVATE
    return 1       ; MA_ACTIVATE (default) for every other window
}

OnOrbLButtonDown(wParam, lParam, msg, hwnd) {
    global hOrb, g_OrbPress, g_TkBoostUntil, hCmdBg, hCmd, g_CmdOpen, hToast, g_ShowDots
    global g_OrbX, g_OrbY, g_OrbDownSX, g_OrbDownSY, g_OrbStartX, g_OrbStartY, g_OrbDragging, g_OrbSnap
    if (g_CmdOpen && (hwnd = hCmdBg || hwnd = hCmd)) {
        return
    }
    if (hwnd = hToast && g_ShowDots) {
        ; Stop circle: centre (w-18, h/2), radius 11, client coords from lParam
        mx := lParam & 0xFFFF, my := (lParam >> 16) & 0xFFFF
        dx := mx - (136 - 20), dy := my - 20
        if (dx * dx + dy * dy <= 144)
            Agent_Stop("Stopped", true)
        else
            UI_ShowCmdBar()   ; click the capsule to steer mid-task
        return
    }
    if (hwnd != hOrb)
        return
    DllCall("SetCapture", "Ptr", hOrb)
    g_OrbPress := true
    g_OrbDragging := false
    g_OrbSnap := false
    UI_GetCursor(cx, cy)
    g_OrbDownSX := cx, g_OrbDownSY := cy
    g_OrbStartX := g_OrbX, g_OrbStartY := g_OrbY
    SetTimer, UI_DragTimer, 8
    g_TkBoostUntil := A_TickCount + 500
}

OnOrbLButtonUp(wParam, lParam, msg, hwnd) {
    global hOrb, g_OrbPress
    if (hwnd != hOrb || !g_OrbPress)
        return
    UI_OrbRelease()
}

; Mouse release: a move of 5px or more is a drag (snap to nearest top-edge spot), otherwise a click toggles the command bar.
UI_OrbRelease() {
    global g_OrbPress, g_OrbHover, g_OrbClickTick, g_TkBoostUntil
    global g_OrbDragging, g_OrbDownSX, g_OrbDownSY, g_OrbX, g_OrbY, g_OrbSize
    global g_OrbSnap, g_SnapFX, g_SnapFY, g_SnapTX, g_SnapTY, g_SnapT0
    global g_ToastTX, g_ToastTY, g_ToastW, g_ToastH, g_ToastPadR, g_ToastSnapFX, g_ToastSnapFY, g_ToastSnapTX, g_ToastSnapTY
    DllCall("ReleaseCapture")
    g_OrbPress := false
    SetTimer, UI_DragTimer, Off
    g_TkBoostUntil := A_TickCount + 700
    UI_GetCursor(cx, cy)
    moved := Sqrt((cx - g_OrbDownSX) ** 2 + (cy - g_OrbDownSY) ** 2)
    if (g_OrbDragging || moved >= 5) {
        g_OrbDragging := false
        x1 := 12
        x2 := Round((A_ScreenWidth - g_OrbSize) / 2)
        x3 := A_ScreenWidth - g_OrbSize - 12
        best := x1
        bd := Abs(g_OrbX - x1)
        if (Abs(g_OrbX - x2) < bd) {
            best := x2
            bd := Abs(g_OrbX - x2)
        }
        if (Abs(g_OrbX - x3) < bd)
            best := x3
        g_SnapFX := g_OrbX, g_SnapFY := g_OrbY
        g_SnapTX := best, g_SnapTY := 2
        g_SnapT0 := A_TickCount
        g_ToastSnapFX := g_ToastTX, g_ToastSnapFY := g_ToastTY
        UI_ToastPos(g_ToastW - g_ToastPadR, g_ToastH, tx, ty, best, 2)
        g_ToastSnapTX := tx, g_ToastSnapTY := ty
        g_OrbSnap := true
        return
    }
    if (g_OrbHover) {
        g_OrbClickTick := A_TickCount
        UI_ToggleCmdBar()
    }
}

; Called every tick: tracks the drag in real time and finishes the press if the button was let go off the orb.
UI_OrbHoverStep() {
    global g_OrbX, g_OrbY, g_OrbSize, g_OrbHover, g_OrbPress, g_TkBoostUntil
    global g_OrbDragging, g_OrbDownSX, g_OrbDownSY, g_OrbStartX, g_OrbStartY
    UI_OrbDragStep()
    VarSetCapacity(pt, 8, 0)
    DllCall("GetCursorPos", "Ptr", &pt)
    dx := NumGet(pt, 0, "Int") - (g_OrbX + g_OrbSize / 2.0)
    dy := NumGet(pt, 4, "Int") - (g_OrbY + g_OrbSize / 2.0)
    h := (dx * dx + dy * dy <= 31 * 31)
    if (h != g_OrbHover) {
        g_OrbHover := h
        g_TkBoostUntil := A_TickCount + 600
    }
}

; Eases the orb to its snap point (260ms, ease-out cubic); the toast follows.
UI_OrbSnapStep() {
    global g_OrbX, g_OrbY, g_OrbSnap, g_SnapFX, g_SnapFY, g_SnapTX, g_SnapTY, g_SnapT0
    global hOrb, hToast, g_ToastHdc, g_ShowDots, g_ToastTX, g_ToastTY, g_ToastSnapFX, g_ToastSnapFY, g_ToastSnapTX, g_ToastSnapTY
    static SWP := 0x0001 | 0x0004 | 0x0010 | 0x0200   ; NOSIZE|NOZORDER|NOACTIVATE|NOOWNERZORDER
    if (!g_OrbSnap)
        return
    t := (A_TickCount - g_SnapT0) / 260.0
    if (t >= 1) {
        g_OrbSnap := false
        g_OrbX := g_SnapTX, g_OrbY := g_SnapTY
        e := 1
    } else {
        e := 1 - (1 - t) ** 3
        g_OrbX := Round(g_SnapFX + (g_SnapTX - g_SnapFX) * e)
        g_OrbY := Round(g_SnapFY + (g_SnapTY - g_SnapFY) * e)
    }
    DllCall("SetWindowPos", "Ptr", hOrb, "Ptr", 0, "Int", g_OrbX, "Int", g_OrbY, "Int", 0, "Int", 0, "UInt", SWP)
    if (g_ToastHdc && !g_ShowDots) {
        g_ToastTX := Round(g_ToastSnapFX + (g_ToastSnapTX - g_ToastSnapFX) * e)
        g_ToastTY := Round(g_ToastSnapFY + (g_ToastSnapTY - g_ToastSnapFY) * e)
        DllCall("SetWindowPos", "Ptr", hToast, "Ptr", 0, "Int", g_ToastTX, "Int", g_ToastTY, "Int", 0, "Int", 0, "UInt", SWP)
    }
}

; Card position under the orb. Alignment slides continuously with the orb's x:
; snapped top-left -> card left edge on the orb's left edge, top-center -> centered, top-right -> right edges aligned.
UI_ToastPos(w, h, ByRef tx, ByRef ty, ox := "", oy := "") {
    global g_OrbX, g_OrbY, g_OrbSize, g_OrbDragging, g_OrbStartX, g_OrbStartY
    ; while the orb is held and dragged, a new card spawns at the orb's original snapped slot
    if (ox = "")
        ox := g_OrbDragging ? g_OrbStartX : g_OrbX
    if (oy = "")
        oy := g_OrbDragging ? g_OrbStartY : g_OrbY
    span := A_ScreenWidth - g_OrbSize - 24
    f := (span > 0) ? (ox - 12) / span : 0.5
    f := Max(0.0, Min(1.0, f))
    tx := Round(ox + (g_OrbSize - w) * f)
    tx := Max(12, Min(tx, A_ScreenWidth - w - 12))
    ty := oy + g_OrbSize - 10
    if (ty + h > A_ScreenHeight - 12)
        ty := Max(12, A_ScreenHeight - h - 12)
}

; Keeps a visible toast anchored under the orb at its current position.
UI_MoveToast() {
    global g_ToastPadR, hToast, g_ToastHdc, g_ToastTX, g_ToastTY, g_ToastW, g_ToastH
    global g_OrbX, g_OrbY, g_OrbSize, g_ToastHideTick, g_ShowDots, g_StreamCustomPos
    if (!g_ToastHdc || g_ShowDots || g_StreamCustomPos)
        return
    UI_ToastPos(g_ToastW - g_ToastPadR, g_ToastH, tx, ty)
    g_ToastTX := tx, g_ToastTY := ty
    alpha := 255
    if (g_ToastHideTick > 0) {
        rem := g_ToastHideTick - A_TickCount
        if (rem < 260)
            alpha := Round(255 * Max(0, rem) / 260.0)
    }
    UpdateLayeredWindow(hToast, g_ToastHdc, tx, ty, g_ToastW, g_ToastH, alpha)
}

; Moves the orb and its toast with SetWindowPos only (no re-render), so each frame is cheap.
UI_MoveOrbWin() {
    global g_ToastPadR, hOrb, hToast, g_OrbX, g_OrbY, g_OrbSize, g_ToastHdc, g_ToastW, g_ToastH, g_ToastTX, g_ToastTY, g_ToastHideTick, g_ShowDots
    static SWP := 0x0001 | 0x0004 | 0x0010 | 0x0200   ; NOSIZE|NOZORDER|NOACTIVATE|NOOWNERZORDER
    DllCall("SetWindowPos", "Ptr", hOrb, "Ptr", 0, "Int", g_OrbX, "Int", g_OrbY, "Int", 0, "Int", 0, "UInt", SWP)
    if (!g_ToastHdc || g_ShowDots)
        return
    UI_ToastPos(g_ToastW - g_ToastPadR, g_ToastH, tx, ty)
    g_ToastTX := tx, g_ToastTY := ty
    DllCall("SetWindowPos", "Ptr", hToast, "Ptr", 0, "Int", tx, "Int", ty, "Int", 0, "Int", 0, "UInt", SWP)
}

; Drag tracking. Runs from its own fast timer while the button is held, so it is not stuck behind the 16ms UI tick.
UI_OrbDragStep() {
    global g_OrbX, g_OrbY, g_OrbSize, g_OrbPress, g_OrbDragging, g_OrbDownSX, g_OrbDownSY, g_OrbStartX, g_OrbStartY, hOrb
    if (!g_OrbPress)
        return
    if (!GetKeyState("LButton", "P") && !GetKeyState("LButton")) {
        UI_OrbRelease()
        return
    }
    UI_GetCursor(cx, cy)
    if (!g_OrbDragging && Sqrt((cx - g_OrbDownSX) ** 2 + (cy - g_OrbDownSY) ** 2) >= 5)
        g_OrbDragging := true
    if (!g_OrbDragging)
        return
    nx := g_OrbStartX + (cx - g_OrbDownSX)
    ny := g_OrbStartY + (cy - g_OrbDownSY)
    nx := Max(0, Min(nx, A_ScreenWidth - g_OrbSize))
    ny := Max(0, Min(ny, A_ScreenHeight - g_OrbSize))
    if (nx != g_OrbX || ny != g_OrbY) {
        g_OrbX := nx, g_OrbY := ny
        ; drag moves only the orb; the visible toast stays put until release
        static SWP := 0x0001 | 0x0004 | 0x0010 | 0x0200
        DllCall("SetWindowPos", "Ptr", hOrb, "Ptr", 0, "Int", g_OrbX, "Int", g_OrbY, "Int", 0, "Int", 0, "UInt", SWP)
    }
}

UI_DragTimer() {
    global g_OrbPress
    if (!g_OrbPress) {
        SetTimer, UI_DragTimer, Off
        return
    }
    UI_OrbDragStep()
}

UI_GetCursor(ByRef x, ByRef y) {
    VarSetCapacity(pt, 8, 0)
    DllCall("GetCursorPos", "Ptr", &pt)
    x := NumGet(pt, 0, "Int")
    y := NumGet(pt, 4, "Int")
}

UI_InitToast() {
    global hToast
    Gui, Toast:New, +AlwaysOnTop -Caption +ToolWindow +E0x80000 +E0x20 +E0x08000000 +HwndhToast
    Gui, Toast:Show, x0 y0 w1 h1 Hide
}

; ---- DirectWrite / Direct2D color text (emoji in color) ----
UI_DWInit() {
    global g_D2DF, g_DWF, g_D2DRT
    static tried := false, ok := false
    if (tried)
        return ok
    tried := true
    DllCall("LoadLibrary", "Str", "d2d1.dll")
    DllCall("LoadLibrary", "Str", "dwrite.dll")
    VarSetCapacity(iidD2D, 16, 0)
    DllCall("ole32\CLSIDFromString", "WStr", "{06152247-6F50-465A-9245-118BFD3B6007}", "Ptr", &iidD2D)
    pF := 0
    if (DllCall("d2d1\D2D1CreateFactory", "UInt", 0, "Ptr", &iidD2D, "Ptr", 0, "Ptr*", pF) != 0 || !pF)
        return false
    VarSetCapacity(iidDW, 16, 0)
    DllCall("ole32\CLSIDFromString", "WStr", "{B859EE5A-D838-4B5B-A2E8-1ADC7D93DB48}", "Ptr", &iidDW)
    pDW := 0
    if (DllCall("dwrite\DWriteCreateFactory", "UInt", 0, "Ptr", &iidDW, "Ptr*", pDW) != 0 || !pDW)
        return false
    VarSetCapacity(rp, 28, 0)
    NumPut(87, rp, 4, "UInt")   ; B8G8R8A8_UNORM
    NumPut(1, rp, 8, "UInt")    ; premultiplied alpha
    pRT := 0
    if (DllCall(NumGet(NumGet(pF + 0) + 16 * A_PtrSize), "Ptr", pF, "Ptr", &rp, "Ptr*", pRT) != 0 || !pRT)
        return false
    DllCall(NumGet(NumGet(pRT + 0) + 51 * A_PtrSize), "Ptr", pRT, "Float", 96, "Float", 96)   ; SetDpi
    DllCall(NumGet(NumGet(pRT + 0) + 34 * A_PtrSize), "Ptr", pRT, "UInt", 2)                  ; grayscale text AA
    g_D2DF := pF, g_DWF := pDW, g_D2DRT := pRT
    ok := true
    return true
}

UI_DWFormat(fontSize) {
    global g_DWF
    pFmt := 0
    hr := DllCall(NumGet(NumGet(g_DWF + 0) + 15 * A_PtrSize), "Ptr", g_DWF, "WStr", "Segoe UI Emoji", "Ptr", 0
        , "Int", 400, "Int", 0, "Int", 5, "Float", fontSize, "WStr", "en-us", "Ptr*", pFmt)
    return (hr = 0) ? pFmt : 0
}

UI_DWMeasure(text, maxW, fontSize) {
    global g_DWF
    if (!UI_DWInit())
        return ""
    pFmt := UI_DWFormat(fontSize)
    if (!pFmt)
        return ""
    pLay := 0
    hr := DllCall(NumGet(NumGet(g_DWF + 0) + 18 * A_PtrSize), "Ptr", g_DWF, "WStr", text, "UInt", StrLen(text)
        , "Ptr", pFmt, "Float", maxW, "Float", 2000, "Ptr*", pLay)
    res := ""
    if (hr = 0 && pLay) {
        VarSetCapacity(mt, 36, 0)
        if (DllCall(NumGet(NumGet(pLay + 0) + 60 * A_PtrSize), "Ptr", pLay, "Ptr", &mt) = 0)
            res := {w: NumGet(mt, 8, "Float"), h: NumGet(mt, 16, "Float")}
        DllCall(NumGet(NumGet(pLay + 0) + 2 * A_PtrSize), "Ptr", pLay)
    }
    DllCall(NumGet(NumGet(pFmt + 0) + 2 * A_PtrSize), "Ptr", pFmt)
    return res
}

; Like UI_DWMeasure, plus the end-of-text caret (cx, cy = x and vertical centre of the last line, lh = line height).
UI_DWMeasureEx(text, maxW, fontSize) {
    global g_DWF
    if (!UI_DWInit())
        return ""
    pFmt := UI_DWFormat(fontSize)
    if (!pFmt)
        return ""
    pLay := 0
    hr := DllCall(NumGet(NumGet(g_DWF + 0) + 18 * A_PtrSize), "Ptr", g_DWF, "WStr", text, "UInt", StrLen(text)
        , "Ptr", pFmt, "Float", maxW, "Float", 2000, "Ptr*", pLay)
    res := ""
    if (hr = 0 && pLay) {
        VarSetCapacity(mt, 36, 0)
        if (DllCall(NumGet(NumGet(pLay + 0) + 60 * A_PtrSize), "Ptr", pLay, "Ptr", &mt) = 0) {
            res := {w: NumGet(mt, 8, "Float"), h: NumGet(mt, 16, "Float"), cx: 0.0, cy: 0.0, lh: 20.0}
            n := StrLen(text)
            px := 0.0, py := 0.0
            VarSetCapacity(hm, 40, 0)
            ; IDWriteTextLayout::HitTestTextPosition(lastChar, trailing=TRUE) = caret just after the final character
            if (n > 0 && DllCall(NumGet(NumGet(pLay + 0) + 65 * A_PtrSize), "Ptr", pLay, "UInt", n - 1, "Int", 1
                , "Float*", px, "Float*", py, "Ptr", &hm) = 0) {
                lh := NumGet(hm, 20, "Float")
                res.cx := px, res.cy := py + lh / 2, res.lh := lh
            } else {
                res.cx := res.w, res.cy := res.h / 2
            }
        }
        DllCall(NumGet(NumGet(pLay + 0) + 2 * A_PtrSize), "Ptr", pLay)
    }
    DllCall(NumGet(NumGet(pFmt + 0) + 2 * A_PtrSize), "Ptr", pFmt)
    return res
}

UI_DWDraw(hdc, text, x, y, w, h, bw, bh, fontSize) {
    global g_D2DRT
    if (!g_D2DRT)
        return false
    pFmt := UI_DWFormat(fontSize)
    if (!pFmt)
        return false
    VarSetCapacity(rc, 16, 0)
    NumPut(0, rc, 0, "Int"), NumPut(0, rc, 4, "Int"), NumPut(bw, rc, 8, "Int"), NumPut(bh, rc, 12, "Int")
    DllCall(NumGet(NumGet(g_D2DRT + 0) + 57 * A_PtrSize), "Ptr", g_D2DRT, "Ptr", hdc, "Ptr", &rc)   ; BindDC
    DllCall(NumGet(NumGet(g_D2DRT + 0) + 48 * A_PtrSize), "Ptr", g_D2DRT)                           ; BeginDraw
    VarSetCapacity(col, 16, 0)
    NumPut(0.973, col, 0, "Float"), NumPut(0.980, col, 4, "Float"), NumPut(0.988, col, 8, "Float"), NumPut(1.0, col, 12, "Float")
    pBr := 0
    DllCall(NumGet(NumGet(g_D2DRT + 0) + 8 * A_PtrSize), "Ptr", g_D2DRT, "Ptr", &col, "Ptr", 0, "Ptr*", pBr)
    VarSetCapacity(lr, 16, 0)
    NumPut(x, lr, 0, "Float"), NumPut(y, lr, 4, "Float"), NumPut(x + w, lr, 8, "Float"), NumPut(y + h, lr, 12, "Float")
    if (pBr)
        DllCall(NumGet(NumGet(g_D2DRT + 0) + 27 * A_PtrSize), "Ptr", g_D2DRT, "WStr", text, "UInt", StrLen(text)
            , "Ptr", pFmt, "Ptr", &lr, "Ptr", pBr, "UInt", 4, "UInt", 0)   ; DrawText, ENABLE_COLOR_FONT
    DllCall(NumGet(NumGet(g_D2DRT + 0) + 49 * A_PtrSize), "Ptr", g_D2DRT, "Ptr", 0, "Ptr", 0)       ; EndDraw
    if (pBr)
        DllCall(NumGet(NumGet(pBr + 0) + 2 * A_PtrSize), "Ptr", pBr)
    DllCall(NumGet(NumGet(pFmt + 0) + 2 * A_PtrSize), "Ptr", pFmt)
    return true
}

; Full-colour emoji text: Direct2D draws into its own zeroed premultiplied 32bpp DIB,
; then GDI+ composites that DIB onto pG. Falls back to GDI+ text if D2D fails.
UI_DrawColorTextGdip(pG, text, x, y, w, h, fontSize) {
    cw := Ceil(w), ch := Ceil(h)
    if (cw < 1 || ch < 1)
        return
    VarSetCapacity(bi, 40, 0)
    NumPut(40, bi, 0, "UInt"), NumPut(cw, bi, 4, "Int"), NumPut(-ch, bi, 8, "Int")   ; negative height: top-down
    NumPut(1, bi, 12, "UShort"), NumPut(32, bi, 14, "UShort")
    pBits := 0
    hTxtBmp := DllCall("gdi32\CreateDIBSection", "Ptr", 0, "Ptr", &bi, "UInt", 0, "Ptr*", pBits, "Ptr", 0, "UInt", 0, "Ptr")
    ok := false
    if (hTxtBmp && pBits) {
        DllCall("kernel32\RtlZeroMemory", "Ptr", pBits, "Ptr", cw * ch * 4)
        hTxtDc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        obm := DllCall("SelectObject", "Ptr", hTxtDc, "Ptr", hTxtBmp, "Ptr")
        ok := UI_DWDraw(hTxtDc, text, 0, 0, w, h, cw, ch, fontSize)
        if (ok) {
            pParBmp := 0
            DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", cw, "Int", ch, "Int", cw * 4, "Int", 0xE200B, "Ptr", pBits, "Ptr*", pParBmp)
            if (pParBmp) {
                DllCall("gdiplus\GdipDrawImageRectI", "Ptr", pG, "Ptr", pParBmp, "Int", Round(x), "Int", Round(y), "Int", cw, "Int", ch)
                DllCall("gdiplus\GdipDisposeImage", "Ptr", pParBmp)
            }
        }
        DllCall("SelectObject", "Ptr", hTxtDc, "Ptr", obm)
        DllCall("DeleteDC", "Ptr", hTxtDc)
        DllCall("DeleteObject", "Ptr", hTxtBmp)
    }
    if (!ok)
        Gdip_DrawText(pG, text, x, y, w, h, "Segoe UI Emoji", fontSize, 0xFFF8FAFC, false, false)
}

; Reading time for a talk-back card: eye-notice latency + per-word reading time, clamped.
; ===== Callout + text-card board =====
; Commands the model can write:
;   CARD: auto | text                 (placed clear of the orb, the bar and other cards)
;   CARD: x,y | text                  (pinned to real screen pixels, pushed clear if it would overlap)
;   CALLOUT: x1,y1,x2,y2 | label      (rounded outline around that screen area)
Board_Init() {
    global g_CardHwnd, g_CardDc, g_CardBm, g_CardOn, g_CardExp, g_CardRect
    if (!IsObject(g_CardOn)) {
        g_CardHwnd := [], g_CardDc := [], g_CardBm := [], g_CardOn := [], g_CardExp := [], g_CardRect := []
    }
}

Board_Name(idx) {
    return (idx >= 11 ? "Callout" : "Card") . idx
}

Board_Slot(idx) {
    global g_CardHwnd
    if (g_CardHwnd[idx])
        return g_CardHwnd[idx]
    name := Board_Name(idx)
    Gui, %name%:New, +AlwaysOnTop -Caption +ToolWindow +E0x80000 +E0x20 +E0x08000000 +HwndhTmp
    Gui, %name%:Show, w10 h10 Hide
    UI_ExcludeFromCapture(hTmp)
    g_CardHwnd[idx] := hTmp
    return hTmp
}

; Rounded frosted card (radius 14) or a callout outline, drawn into its own layered bitmap.
Board_Draw(idx, text, w, h, x, y, alpha, isCallout) {
    global g_CardDc, g_CardBm, g_CardHwnd
    if (g_CardDc[idx]) {
        DllCall("DeleteDC", "Ptr", g_CardDc[idx])
        DllCall("DeleteObject", "Ptr", g_CardBm[idx])
    }
    hbm := CreateDIBSection(w, h)
    dc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    DllCall("SelectObject", "Ptr", dc, "Ptr", hbm, "Ptr")
    Gdip_GraphicsFromHDC(dc, pG)
    Gdip_SetSmoothingMode(pG, 4)
    Gdip_GraphicsClear(pG, 0x00000000)
    if (isCallout) {
        pen := Gdip_CreatePen(0xFF38BDF8, 2.5)
        Gdip_DrawRoundedRectangle(pG, pen, 3, 3, w - 6, h - 6, 12)
        Gdip_DeletePen(pen)
        if (text != "") {   ; label tag inside the top-left corner of the outline
            pw := Min(w - 16, StrLen(text) * 7 + 16)
            tag := Gdip_BrushCreateSolid(0xF2FFFFFF)
            Gdip_FillRoundedRectangle(pG, tag, 8, 8, pw, 22, 8)
            Gdip_DeleteBrush(tag)
            Gdip_DrawText(pG, text, 14, 8, pw - 8, 22, "Segoe UI", 11, 0xFF0E7490, false, false)
        }
    } else {
        Loop, 2 {
            sh := Gdip_BrushCreateSolid(0x12000000)
            Gdip_FillRoundedRectangle(pG, sh, 1 + A_Index, 2 + A_Index, w - 2 - 2 * A_Index, h - 2 - 2 * A_Index, 14)
            Gdip_DeleteBrush(sh)
        }
        body := Gdip_BrushCreateSolid(0xF205070C)
        Gdip_FillRoundedRectangle(pG, body, 1, 1, w - 2, h - 2, 10)
        Gdip_DeleteBrush(body)
        rim := Gdip_CreatePen(0x44CBD5E1, 1)
        Gdip_DrawRoundedRectangle(pG, rim, 1, 1, w - 2, h - 2, 10)
        Gdip_DeletePen(rim)
        UI_DrawColorTextGdip(pG, text, 18, 10, w - 36, h - 20, 15)
    }
    Gdip_DeleteGraphics(pG)
    g_CardDc[idx] := dc, g_CardBm[idx] := hbm
    UpdateLayeredWindow(g_CardHwnd[idx], dc, x, y, w, h, alpha)
}

; Returns "x|y" for a w x h box: the requested spot if free, else the free spot nearest the orb.
Board_Place(w, h, pos) {
    global g_OrbX, g_OrbY, g_OrbSize, g_CmdX, g_CmdY, g_CmdW, g_CmdH, g_CmdOpen, g_CmdAlpha, g_CardOn, g_CardRect
    global hToast, g_ToastTX, g_ToastTY, g_ToastW, g_ToastH
    occ := [g_OrbX "|" g_OrbY "|" g_OrbSize "|" g_OrbSize]
    if (DllCall("IsWindowVisible", "Ptr", hToast))
        occ.Push(g_ToastTX "|" g_ToastTY "|" g_ToastW "|" g_ToastH)
    if (g_CmdOpen || g_CmdAlpha > 0)
        occ.Push(g_CmdX "|" g_CmdY "|" g_CmdW "|" g_CmdH)
    for idx, on in g_CardOn
        if (on)
            occ.Push(g_CardRect[idx])
    cx0 := g_OrbX + g_OrbSize / 2, cy0 := g_OrbY + g_OrbSize / 2
    if (RegExMatch(pos, "^\s*(-?\d+)\s*,\s*(-?\d+)", m)) {
        px := Max(8, Min(m1 + 0, A_ScreenWidth - w - 8))
        py := Max(8, Min(m2 + 0, A_ScreenHeight - h - 8))
        if (Board_Free(px, py, w, h, occ))
            return px "|" py
        cx0 := px + w / 2, cy0 := py + h / 2   ; nudge to the closest free spot near the AI's chosen x,y
    }
    best := "", bestD := 1e12
    yMax := A_ScreenHeight - h - 8, xMax := A_ScreenWidth - w - 8
    Loop {
        yy := 8 + (A_Index - 1) * 24
        if (yy > yMax)
            break
        Loop {
            xx := 8 + (A_Index - 1) * 24
            if (xx > xMax)
                break
            if (Board_Free(xx, yy, w, h, occ)) {
                d := (xx + w / 2 - cx0) ** 2 + (yy + h / 2 - cy0) ** 2
                if (d < bestD)
                    bestD := d, best := xx "|" yy
            }
        }
    }
    return (best != "") ? best : "8|8"
}

Board_Free(x, y, w, h, occ) {
    for i, r in occ {
        parts := StrSplit(r, "|")
        if (x < parts[1] + parts[3] + 8 && x + w + 8 > parts[1] && y < parts[2] + parts[4] + 8 && y + h + 8 > parts[2])
            return false
    }
    return true
}

; Real text height for a card of width w (DrawTextW with DT_CALCRECT, Segoe UI 12pt).
Board_MeasureH(text, w) {
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    hf := DllCall("CreateFontW", "Int", -16, "Int", 0, "Int", 0, "Int", 0, "Int", 400, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 1, "UInt", 0, "UInt", 0, "UInt", 5, "UInt", 0, "WStr", "Segoe UI", "Ptr")
    old := DllCall("SelectObject", "Ptr", hdc, "Ptr", hf, "Ptr")
    VarSetCapacity(rc, 16, 0)
    NumPut(w - 32, rc, 8, "Int")
    DllCall("DrawTextW", "Ptr", hdc, "WStr", text, "Int", -1, "Ptr", &rc, "UInt", 0x410)   ; DT_CALCRECT | DT_WORDBREAK
    h := NumGet(rc, 12, "Int")
    DllCall("SelectObject", "Ptr", hdc, "Ptr", old, "Ptr")
    DllCall("DeleteObject", "Ptr", hf)
    DllCall("DeleteDC", "Ptr", hdc)
    return h
}

Board_Hide(idx) {
    global g_CardOn, g_CardRect
    Board_Init()
    name := Board_Name(idx)
    Gui, %name%:Hide
    g_CardOn[idx] := false, g_CardRect[idx] := ""
}

; Live reply text streams into card slot 4 while the model writes. Its position is fixed when it first appears.
Board_Live(text) {
    global g_CardOn, g_CardRect, g_LiveX, g_LiveY
    Board_Init()
    text := Trim(StrReplace(text, "`r`n", "`n"), " `t`r`n")
    if (text = "") {
        Board_Hide(4)
        return
    }
    w := 300
    h := Min(260, Max(44, Board_MeasureH(text, w) + 32))
    if (!g_CardOn[4]) {
        placed := StrSplit(Board_Place(w, h, "auto"), "|")
        g_LiveX := placed[1], g_LiveY := placed[2]
    }
    Board_Slot(4)
    Board_Draw(4, text, w, h, g_LiveX, g_LiveY, 255, false)
    name := Board_Name(4)
    Gui, %name%:Show, x%g_LiveX% y%g_LiveY% w%w% h%h% NA
    UI_CmdOnTop()
    g_CardOn[4] := true, g_CardExp[4] := 0
    g_CardRect[4] := g_LiveX "|" g_LiveY "|" w "|" h
}

Board_Reply(text, dur := 5000) {
    global g_CardOn, g_CardExp, g_CardRect
    Board_Init()
    text := Trim(StrReplace(text, "`r`n", "`n"), " `t`r`n")
    cards := [], calls := [], rest := ""
    Loop, Parse, text, `n, `r
    {
        ln := Trim(A_LoopField)
        if (RegExMatch(ln, "i)^CARD:\s*(\S+?)\s*\|\s*(.+)$", m))
            cards.Push([m1, m2])
        else if (RegExMatch(ln, "i)^CALLOUT:\s*(\d+)[,\s]+(\d+)[,\s]+(\d+)[,\s]+(\d+)\s*(?:\|\s*(.*))?$", c))
            calls.Push([c1, c2, c3, c4, c5])
        else
            rest .= (rest = "" ? "" : "`n") . A_LoopField
    }
    rest := Trim(rest, " `t`r`n")
    Board_Hide(4)
    if (rest != "")
        cards.Push(["auto", rest])
    if (!cards.Length() && !calls.Length())
        return

    k := 0
    for i, c in calls {
        idx := 11 + Mod(k++, 2)
        Board_Callout(idx, c[1], c[2], c[3], c[4], dur, c[5])
    }
    global g_StreamCustomPos, g_StreamCX, g_StreamCY
    usedPrimary := false
    for i, c in cards {
        if (!usedPrimary) {
            usedPrimary := true
            if (RegExMatch(c[1], "^\s*(-?\d+)\s*,\s*(-?\d+)", cm)) {
                g_StreamCustomPos := true, g_StreamCX := cm1 + 0, g_StreamCY := cm2 + 0
            } else {
                g_StreamCustomPos := false
            }
            UI_ShowToast(c[2], dur, "idle")
            continue
        }
        idx := 0
        Loop, 4
            if (!g_CardOn[A_Index]) {
                idx := A_Index
                break
            }
        if (!idx)
            idx := 1
        g_CardOn[idx] := false
        dwm := UI_DWMeasureEx(c[2], 320, 15)
        w := IsObject(dwm) ? Min(356, Max(120, Ceil(dwm.w) + 36)) : 320
        h := IsObject(dwm) ? Min(260, Max(44, Round(dwm.h) + 24)) : Min(260, Max(44, Board_MeasureH(c[2], w) + 24))
        placed := StrSplit(Board_Place(w, h, c[1]), "|")
        x := placed[1], y := placed[2]
        Board_Slot(idx)
        Board_Draw(idx, c[2], w, h, x, y, 255, false)
        name := Board_Name(idx)
        Gui, %name%:Show, x%x% y%y% w%w% h%h% NA
        UI_CmdOnTop()
        g_CardOn[idx] := true, g_CardExp[idx] := (dur > 0) ? A_TickCount + dur : 0
        g_CardRect[idx] := x "|" y "|" w "|" h
    }
}

Board_Callout(idx, x1, y1, x2, y2, dur, label := "") {
    global g_CardOn, g_CardExp, g_CardRect
    x := x1 - 4, y := y1 - 4, w := Max(12, x2 - x1 + 8), h := Max(12, y2 - y1 + 8)
    Board_Slot(idx)
    Board_Draw(idx, label, w, h, x, y, 255, true)
    name := Board_Name(idx)
    Gui, %name%:Show, x%x% y%y% w%w% h%h% NA
    UI_CmdOnTop()
    g_CardOn[idx] := true, g_CardExp[idx] := (dur > 0) ? A_TickCount + dur : 0
    g_CardRect[idx] := x "|" y "|" w "|" h
}

; Called from UI_Tick: fades out and hides expired cards and callouts.
Board_Tick() {
    global g_CardOn, g_CardExp, g_CardRect, g_CardHwnd, g_CardDc
    Board_Init()
    now := A_TickCount
    for idx, on in g_CardOn {
        if (!on)
            continue
        exp := g_CardExp[idx]
        if (!exp || now < exp)
            continue
        ft := now - exp
        name := Board_Name(idx)
        if (ft >= 200) {
            Gui, %name%:Hide
            g_CardOn[idx] := false, g_CardRect[idx] := ""
            continue
        }
        r := StrSplit(g_CardRect[idx], "|")
        UpdateLayeredWindow(g_CardHwnd[idx], g_CardDc[idx], r[1], r[2], r[3], r[4], Round(255 * (1 - ft / 200)))
    }
}

UI_CalcReadDuration(text) {
    norm := Trim(RegExReplace(text, "\s+", " "))
    wordCount := 0
    if (norm != "") {
        Loop, Parse, norm, %A_Space%
            if (A_LoopField != "")
                wordCount++
    }
    ms := 1400 + (wordCount * 260)
    return Min(16000, Max(3500, ms))
}

UI_ShowToast(text, durationMs := 5500, mode := "") {
    if (durationMs < 0)
        durationMs := UI_CalcReadDuration(text)
    global g_ToastPadR, hToast, g_OrbX, g_OrbY, g_OrbSize, g_ToastHideTick, g_AgentState, g_StreamActive, g_ToastHover
    global g_ToastHdc, g_ToastBmp, g_ToastObm, g_ToastTX, g_ToastTY, g_ToastW, g_ToastH
    if (mode = "")
        mode := g_AgentState
    global g_Running
    if (mode = "acting" && g_Running)
        return   ; intermediate notes never replace the Working capsule mid-task

    global g_ShowDots
    if (g_ShowDots) {
        UI_StreamUpdate(text, true, durationMs, mode)
        return
    }
    g_ShowDots := false
    UI_ToastClickable(false)
    g_ToastHover := false
    g_ToastHideTick := 0   ; a stale expired tick let the timer hide this toast mid-fade
    text := StrReplace(text, "`r`n", "`n")
    text := Trim(text, " `t`r`n")
    if (text = "")
        return

    ; A streaming card is already on screen: morph it in place (no slide-in) and let it own the auto-hide timer.
    global g_StreamDone, g_StreamText, g_StreamDur
    if (g_StreamActive && g_StreamDone && text = g_StreamText) {
        g_StreamDur := durationMs   ; same text: don't restart the exit animation
        return
    }
    if (g_StreamActive && UI_StreamUpdate(text, true, durationMs, mode))
        return

    fontSize := 15
    maxTextW := 540
    padLeft  := 18
    padRight := 18
    padTop   := 10
    padBot   := 10

    ; Measure with DirectWrite (color emoji); fall back to GDI+ if unavailable
    useDW := false
    dwm := UI_DWMeasureEx(text, maxTextW, fontSize)
    if (IsObject(dwm)) {
        useDW := true
        measH := dwm.h
        measW := (measH < 28 && !InStr(text, "`n") && dwm.cx > 0) ? dwm.cx : dwm.w
    }
    if (!useDW) {
    hMeasBmp := 0
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 8, "Int", 8, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", hMeasBmp)
    pMG := 0
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", hMeasBmp, "Ptr*", pMG)
    pFam := 0, pFont := 0, pFmt := 0
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI Emoji", "Ptr", 0, "Ptr*", pFam)
    DllCall("gdiplus\GdipCreateFont", "Ptr", pFam, "Float", fontSize, "Int", 0, "Int", 0, "Ptr*", pFont)
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", pFmt)
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", pFmt, "Int", 0)
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", pFmt, "Int", 0)

    VarSetCapacity(layoutRc, 16, 0)
    NumPut(0, layoutRc, 0, "Float"), NumPut(0, layoutRc, 4, "Float")
    NumPut(maxTextW, layoutRc, 8, "Float"), NumPut(420, layoutRc, 12, "Float")
    VarSetCapacity(boundRc, 16, 0)
    DllCall("gdiplus\GdipMeasureString", "Ptr", pMG, "WStr", text, "Int", -1
        , "Ptr", pFont, "Ptr", &layoutRc, "Ptr", pFmt, "Ptr", &boundRc, "Int*", 0, "Int*", 0)
    measW := NumGet(boundRc, 8, "Float")
    measH := NumGet(boundRc, 12, "Float")

    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pFmt)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", pFont)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", pFam)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pMG)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", hMeasBmp)
    }

    w := Ceil(measW) + padLeft + padRight
    if (w > maxTextW + padLeft + padRight)
        w := maxTextW + padLeft + padRight

    minH := (measH < 28 && !InStr(text, "`n")) ? 40 : 54   ; single-line pills stay compact
    h := Round(measH + padTop + padBot + 4)
    if (h < minH)
        h := minH
    maxH := A_ScreenHeight - (g_OrbY + g_OrbSize - 10) - 12   ; the card grows downward; never past the screen bottom
    if (h > maxH)
        h := Max(minH, maxH)

    singleLine := (measH < 28 && !InStr(text, "`n"))
    radius := 10

    UI_ToastPos(w, h, tx, ty)

    hbm := CreateDIBSection(w, h)
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    obm := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
    Gdip_GraphicsFromHDC(hdc, pGraphics)
    Gdip_SetSmoothingMode(pGraphics, 4)
    Gdip_SetTextRenderingHint(pGraphics, 5)
    Gdip_GraphicsClear(pGraphics, 0x00000000)

    ; frosted dark-glass fill, soft 1px inner border (amber only for confirm prompts); no status dot
    borderClr := (mode = "confirm") ? 0x99F59E0B : 0x44CBD5E1

    pBg := Gdip_BrushCreateSolid(0xEB0D121E)
    Gdip_FillRoundedRectangle(pGraphics, pBg, 1, 1, w - 2, h - 2, radius)
    Gdip_DeleteBrush(pBg)

    pPen := Gdip_CreatePen(borderClr, 1)
    Gdip_DrawRoundedRectangle(pGraphics, pPen, 1, 1, w - 2, h - 2, radius)
    Gdip_DeletePen(pPen)

    textY := singleLine ? Round((h - measH) / 2) : (padTop - 1)
    textH := singleLine ? Ceil(measH) + 2 : (h - padTop - padBot + 4)
    UI_DrawColorTextGdip(pGraphics, text, padLeft, textY, w - padLeft - padRight, textH, fontSize)

    Gdip_DeleteGraphics(pGraphics)
    ; keep the surface so the tick can fade it out; fade/slide in right now
    UI_ToastFree()
    g_ToastHdc := hdc, g_ToastBmp := hbm, g_ToastObm := obm
    g_ToastTX := tx, g_ToastTY := ty, g_ToastW := w, g_ToastH := h, g_ToastPadR := 0
    UpdateLayeredWindow(hToast, hdc, tx, ty + 10, w, h, 0)
    Gui, Toast:Show, x%tx% y%ty% w%w% h%h% NA
    UI_CmdOnTop()
    Loop, 7 {
        fi := A_Index / 7.0
        ee := 1 - (1 - fi) ** 3
        UpdateLayeredWindow(hToast, hdc, tx, ty + Round((1 - ee) * 10), w, h, Round(255 * ee))
        Sleep, 7
    }

    g_ToastHideTick := (durationMs > 0) ? (A_TickCount + durationMs) : 0
}


; ============================================================================
; LIVE STREAMING CARD (Skydive style): card eases to the measured text bounds
; while a white ball runs ahead of the incoming words, then morphs into the card colour.
; ============================================================================
UI_StreamUpdate(text, isDone := false, durationMs := -1, mode := "") {
    global g_StreamActive, g_StreamDone, g_StreamText, g_StreamMode, g_StreamW, g_StreamH, g_StreamTW, g_StreamTH
    global g_StreamR, g_StreamTR, g_StreamPadL, g_StreamTextY, g_StreamTextW, g_StreamTextH
    global g_BallScale, g_BallColorBlend, g_BallX, g_BallY, g_BallTargetX, g_BallTargetY, g_BallDoneScale, g_BallGone
    global g_StreamDoneTick, g_StreamLast, g_StreamShowTick, g_StreamFadeIn, g_StreamDur, g_StreamHidePending, g_StreamForce
    global g_ShowDots, g_ToastHideTick, g_ToastHdc, g_ToastW, g_ToastH, hToast, g_OrbY, g_OrbSize, g_BallAppearTick, g_ToastPadR
    text := Trim(StrReplace(text, "`r`n", "`n"), " `t`r`n")
    if (text = "")
        return false
    meas := UI_DWMeasureEx(text, 540, 15)
    if (!IsObject(meas))
        return false

    padL := 18, padR := 18, padT := 10, padB := 10
    single := (meas.h < 28 && !InStr(text, "`n"))
    actualW := (single && meas.cx > 0) ? meas.cx : meas.w
    tw := Ceil(actualW) + padL + padR
    tw := Min(tw, 540 + padL + padR)
    th := Max(single ? 40 : 54, Round(meas.h + padT + padB + 4))
    maxH := A_ScreenHeight - (g_OrbY + g_OrbSize - 10) - 12
    if (th > maxH)
        th := Max(single ? 40 : 54, maxH)
    g_StreamTW := tw, g_StreamTH := th, g_StreamTR := 10
    g_StreamPadL := padL
    g_StreamTextY := single ? Round((th - meas.h) / 2) : (padT - 1)
    g_StreamTextW := tw - padL - padR
    g_StreamTextH := single ? Ceil(meas.h) + 2 : (th - padT - padB + 4)

    ; caret target: just ahead of the last character (a bit tighter once the reply is finished)
    ; streaming: just ahead of the last character, inside the pill. finished: just outside the pill's right end.
    g_BallTargetX := isDone ? (tw + 10) : Min(padL + meas.cx + 9, tw - 12)
    g_BallTargetY := g_StreamTextY + meas.cy

    now := A_TickCount
    if (!g_StreamActive) {
        g_StreamActive := true
        vis := DllCall("IsWindowVisible", "Ptr", hToast)
        if (g_ShowDots) {
            g_StreamW := 136.0, g_StreamH := 40.0, g_StreamR := 10.0, g_StreamFadeIn := false
        } else if (vis && g_ToastHdc && g_ToastW > 0) {
            g_StreamW := (g_ToastW - g_ToastPadR) + 0.0, g_StreamH := g_ToastH + 0.0, g_StreamFadeIn := false
            g_StreamR := 10.0
        } else {
            g_StreamW := 120.0, g_StreamH := 40.0, g_StreamR := 10.0, g_StreamFadeIn := true, g_StreamShowTick := now
        }
        g_ShowDots := false
UI_ToastClickable(false)
        g_ToastHideTick := 0
        g_StreamDone := false, g_BallGone := false, g_StreamHidePending := false
        g_BallScale := 0.0, g_BallColorBlend := 0.0, g_BallAppearTick := now
        g_BallX := padL, g_BallY := g_BallTargetY
        g_StreamLast := now
    }
    g_StreamText := text
    g_StreamMode := mode

    if (isDone) {
        if (durationMs < 0)
            durationMs := UI_CalcReadDuration(text)
        g_StreamDur := durationMs
        if (!g_StreamDone) {
            g_StreamDone := true
            g_BallExited := false, g_BallExitTick := 0
            g_StreamDoneTick := now
            g_BallScale := 1.0, g_BallColorBlend := 0.0   ; stays full white while it exits
            g_ToastHideTick := 0
            g_BallGone := false
            g_StreamHidePending := true
        } else if (g_BallGone) {
            g_StreamHidePending := false
            g_ToastHideTick := (durationMs > 0) ? now + durationMs : 0   ; in-place update of a finished card
        } else {
            g_StreamHidePending := true
        }
    } else if (g_StreamDone) {
        ; generation restarted: bring the ball back and hold the card open
        g_StreamDone := false, g_BallGone := false, g_StreamHidePending := false
        g_BallScale := 0.0, g_BallColorBlend := 0.0, g_BallAppearTick := now
        g_BallX := padL, g_BallY := g_BallTargetY
        g_ToastHideTick := 0
    }
    g_StreamForce := true
    UI_StreamTick()
    return true
}

UI_StreamTick() {
    global g_StreamActive
    static busy := false
    if (!g_StreamActive || busy)
        return
    busy := true
    UI_StreamTickCore()
    busy := false
}

UI_StreamTickCore() {
    global g_StreamActive, g_StreamDone, g_StreamW, g_StreamH, g_StreamTW, g_StreamTH, g_StreamR, g_StreamTR, g_StreamLastEff
    global g_BallScale, g_BallColorBlend, g_BallX, g_BallY, g_BallTargetX, g_BallTargetY, g_BallDoneScale, g_BallGone
    global g_StreamDoneTick, g_StreamLast, g_StreamShowTick, g_StreamFadeIn, g_StreamDur, g_StreamHidePending, g_StreamForce
    global g_ToastHideTick, g_BallAppearTick, g_BallExited, g_BallExitTick
    now := A_TickCount
    dt := (now - g_StreamLast) / 1000.0
    if (dt > 0.05)
        dt := 0.05
    g_StreamLast := now
    need := g_StreamForce
    g_StreamForce := false

    ; card size / corner radius ease toward the measured text bounds (exponential damping)
    kS := 1 - Exp(-dt * 14)
    dW := g_StreamTW - g_StreamW, dH := g_StreamTH - g_StreamH
    if (Abs(dW) > 0.35 || Abs(dH) > 0.35) {
        g_StreamW += dW * kS, g_StreamH += dH * kS
        need := true
    } else if (dW != 0 || dH != 0) {
        g_StreamW := g_StreamTW + 0.0, g_StreamH := g_StreamTH + 0.0
        need := true
    }
    g_StreamR += (g_StreamTR - g_StreamR) * kS
    eff := Round(Min(g_StreamH / 2, g_StreamR))
    if (eff != g_StreamLastEff) {
        g_StreamLastEff := eff
        need := true
    }

    ; ball: appear -> run ahead of the text -> finish & morph into the card colour
    if (!g_StreamDone) {
        pa := (now - g_BallAppearTick) / 140.0   ; pop in 0 -> 1 over ~140ms, then stay perfectly steady
        if (pa < 1) {
            g_BallScale := 1 - (1 - pa) ** 3
            need := true
        } else
            g_BallScale := 1.0
        g_BallColorBlend := 0.0
    } else if (!g_BallGone) {
        if (!g_BallExited) {
            g_BallScale := 1.0   ; full size during the exit glide; colour follows the edge crossing below
            need := true
        } else {
            g_BallColorBlend := 1.0   ; already black outside the pill
            p := (now - g_BallExitTick - 900) / 550.0       ; 900ms rest beside the pill, then 550ms shrink
            if (p <= 0) {
                g_BallScale := 1.0
            } else {
                if (p > 1)
                    p := 1
                g_BallScale := 1.0 - p * p * (3 - 2 * p)
                if (p >= 1) {
                    g_BallGone := true
                    g_BallScale := 0.0
                }
            }
            need := true
        }
    }
    if (!g_BallGone) {
        kB := 1 - Exp(-dt * (g_StreamDone ? 11 : 13))
        bdx := g_BallTargetX - g_BallX, bdy := g_BallTargetY - g_BallY
        g_BallX += bdx * kB
        g_BallY += bdy * kB
        if (g_StreamDone && !g_BallExited) {
            ; white inside the dark pill, pure black the moment it crosses the right border
            edgeT := (g_BallX - (g_StreamW - 8)) / 12.0
            g_BallColorBlend := Max(0.0, Min(1.0, edgeT))
        }
        if (g_StreamDone && !g_BallExited && g_BallX >= g_StreamTW + 9.0 && Abs(g_StreamTW - g_StreamW) < 2.0) {
            g_BallExited := true
            g_BallExitTick := now
        }
        if (Abs(bdx) > 0.1 || Abs(bdy) > 0.1)
            need := true
    }

    if (g_StreamDone && g_BallGone && g_StreamHidePending) {   ; only after the ball has fully faded out
        g_StreamHidePending := false
        g_ToastHideTick := (g_StreamDur > 0) ? now + g_StreamDur : 0
    }

    alpha := 255
    if (g_StreamFadeIn) {
        a := (now - g_StreamShowTick) / 150.0
        if (a >= 1)
            g_StreamFadeIn := false
        else
            alpha := Round(255 * a), need := true
    }
    if (!need)
        return
    if (g_ToastHideTick > 0 && g_ToastHideTick - now < 260)
        return   ; the tick's fade-out owns the window now
    UI_StreamRender(alpha)
}

UI_StreamRender(alpha) {
    global hToast, g_StreamText, g_StreamMode, g_StreamW, g_StreamH, g_StreamR, g_StreamPadL, g_StreamTextY, g_StreamTextW, g_StreamTextH
    global g_BallScale, g_BallColorBlend, g_BallX, g_BallY, g_BallGone, g_StreamDone
    global g_ToastHdc, g_ToastBmp, g_ToastObm, g_ToastTX, g_ToastTY, g_ToastW, g_ToastH, g_ToastPadR
    w := Max(40, Round(g_StreamW)), h := Max(34, Round(g_StreamH))
    cw := w + 26   ; transparent room on the right so the finished ball can sit outside the pill
    rad := Min(Round(h / 2), Round(g_StreamR))

    hbm := CreateDIBSection(cw, h)
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    obm := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
    Gdip_GraphicsFromHDC(hdc, pG)
    Gdip_SetSmoothingMode(pG, 4)
    Gdip_SetTextRenderingHint(pG, 5)   ; grayscale AA: no ClearType fringes on a transparent layered window
    Gdip_GraphicsClear(pG, 0x00000000)
    DllCall("gdiplus\GdipSetCompositingMode", "Ptr", pG, "Int", 0)   ; SourceOver: no blend artefacts on the transparent layer

    pBg := Gdip_BrushCreateSolid(0xF205070C)
    Gdip_FillRoundedRectangle(pG, pBg, 1, 1, w - 2, h - 2, rad)
    Gdip_DeleteBrush(pBg)
    pPen := Gdip_CreatePen((g_StreamMode = "confirm") ? 0x99F59E0B : 0x44CBD5E1, 1)
    Gdip_DrawRoundedRectangle(pG, pPen, 1, 1, w - 2, h - 2, rad)
    Gdip_DeletePen(pPen)

    static txtHdc := 0, txtBmp := 0, txtObm := 0, lastTxt := "", lastTW := 0, lastTH := 0
    if (g_StreamText != lastTxt || g_StreamTextW != lastTW || g_StreamTextH != lastTH) {
        lastTxt := g_StreamText, lastTW := g_StreamTextW, lastTH := g_StreamTextH
        if (txtHdc) {
            DllCall("SelectObject", "Ptr", txtHdc, "Ptr", txtObm)
            DllCall("DeleteObject", "Ptr", txtBmp)
            DllCall("DeleteDC", "Ptr", txtHdc)
            txtHdc := 0
        }
        twc := Max(1, Ceil(g_StreamTextW)), thc := Max(1, Ceil(g_StreamTextH))
        txtBmp := CreateDIBSection(twc, thc)
        txtHdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        txtObm := DllCall("SelectObject", "Ptr", txtHdc, "Ptr", txtBmp, "Ptr")
        Gdip_GraphicsFromHDC(txtHdc, pTG)
        Gdip_GraphicsClear(pTG, 0x00000000)
        UI_DrawColorTextGdip(pTG, g_StreamText, 0, 0, g_StreamTextW, g_StreamTextH, 15)
        Gdip_DeleteGraphics(pTG)
    }
    if (txtHdc)
        DllCall("msimg32\AlphaBlend", "Ptr", hdc, "Int", Round(g_StreamPadL), "Int", Round(g_StreamTextY), "Int", Ceil(g_StreamTextW), "Int", Ceil(g_StreamTextH)
            , "Ptr", txtHdc, "Int", 0, "Int", 0, "Int", Ceil(g_StreamTextW), "Int", Ceil(g_StreamTextH), "UInt", 0x01FF0000)

    if (g_BallScale > 0.01 && !g_BallGone) {
        ; crisp solid ball: white while streaming, fading to pure black as it finishes; no glow, no pulse
        r := 8 * g_BallScale
        c := Round(255 * (1 - g_BallColorBlend))
        pBall := Gdip_BrushCreateSolid(0xFF000000 | (c << 16) | (c << 8) | c)
        bx := Round(g_BallX), by := Round(g_BallY)
        Gdip_FillEllipse(pG, pBall, bx - r, by - r, r * 2, r * 2)
        Gdip_DeleteBrush(pBall)
    }
    Gdip_DeleteGraphics(pG)

    global g_StreamCustomPos, g_StreamCX, g_StreamCY
    UI_ToastFree()
    g_ToastHdc := hdc, g_ToastBmp := hbm, g_ToastObm := obm
    if (g_StreamCustomPos) {
        tx := Max(8, Min(g_StreamCX, A_ScreenWidth - w - 8))
        ty := Max(8, Min(g_StreamCY, A_ScreenHeight - h - 8))
    } else {
        UI_ToastPos(w, h, tx, ty)
    }
    g_ToastTX := tx, g_ToastTY := ty, g_ToastW := cw, g_ToastH := h, g_ToastPadR := 26
    if (!DllCall("IsWindowVisible", "Ptr", hToast)) {
        Gui, Toast:Show, x%tx% y%ty% w%cw% h%h% NA
    }
    UI_CmdOnTop()
    UpdateLayeredWindow(hToast, hdc, tx, ty + Round((1 - alpha / 255.0) * 8), cw, h, alpha)
}

; Reply text that is safe to show live: no code blocks, no DO:/DONE:/NEED_SCREEN command parts (or their half-typed prefixes).
Stream_Visible(clean) {
    global g_StreamCustomPos, g_StreamCX, g_StreamCY
    t := clean
    Agent_ExtractCodeBlock(t)
    if (RegExMatch(t, "im)^[ \t]*CARD:\s*(-?\d+)\s*,\s*(-?\d+)\s*\|\s*", cm)) {
        g_StreamCustomPos := true, g_StreamCX := cm1 + 0, g_StreamCY := cm2 + 0
    } else if (RegExMatch(t, "im)^[ \t]*CARD:\s*auto\s*\|")) {
        g_StreamCustomPos := false
    }
    t := RegExReplace(t, "im)^[ \t]*CALLOUT:[^\r\n]*$", "")
    t := RegExReplace(t, "im)^[ \t]*CARD:\s*\S+?\s*\|\s*", "")
    t := RegExReplace(t, "s)(?<![A-Za-z])(?:DONE|DO):.*$", "")
    t := RegExReplace(t, "s)(?<![A-Za-z_])NEED_SCREEN.*$", "")
    t := RegExReplace(t, "m)^[ \t]*(?:D|DO|DON|DONE|N|NE|NEE|NEED|NEED_|NEED_S|NEED_SC|NEED_SCR|NEED_SCRE|NEED_SCREE)[ \t]*$", "")
    return Trim(t, " `t`r`n")
}

; Called when generation ends: ball glides to rest and morphs away, then the normal auto-hide timer starts.
Stream_Finish(clean) {
    global g_StreamActive, g_StreamDone, g_StreamText
    vis := Stream_Visible(clean)
    if (vis != "")
        UI_StreamUpdate(vis, true)
    else if (g_StreamActive && !g_StreamDone && g_StreamText != "")
        UI_StreamUpdate(g_StreamText, true)
}

UI_RenderThinkingDots() {
    global hToast, hOrb, g_OrbX, g_OrbY, g_OrbSize, g_StreamActive, g_StreamText
    g_StreamActive := false, g_StreamText := ""
    w := 122, h := 38, radius := 19
    UI_ToastPos(w, h, tx, ty)
    ty := g_OrbY + g_OrbSize - 22   ; tuck the pill under the orb's bottom puff
    UI_ToastClickable(true)

    ; backdrop captured once per position, with the pill hidden so it never captures itself
    static capKey := "", bgHbm := 0, bgSw := 0, bgSh := 0, bgFull := 160, pBase := 0
    key := tx "," ty
    if (key != capKey) {
        capVis := DllCall("IsWindowVisible", "Ptr", hToast)
        if (capVis) {
            DllCall("ShowWindow", "Ptr", hToast, "Int", 0)   ; SW_HIDE
            Sleep, 30
        }
        sw := w // 14, sh := bgFull // 14
        scr := DllCall("GetDC", "Ptr", 0, "Ptr")
        mem := DllCall("CreateCompatibleDC", "Ptr", scr, "Ptr")
        nb := DllCall("CreateCompatibleBitmap", "Ptr", scr, "Int", sw, "Int", sh, "Ptr")
        obm := DllCall("SelectObject", "Ptr", mem, "Ptr", nb, "Ptr")
        DllCall("SetStretchBltMode", "Ptr", mem, "Int", 4)
        DllCall("StretchBlt", "Ptr", mem, "Int", 0, "Int", 0, "Int", sw, "Int", sh, "Ptr", scr, "Int", tx, "Int", ty, "Int", w, "Int", bgFull, "UInt", 0x00CC0020)
        DllCall("SelectObject", "Ptr", mem, "Ptr", obm)
        DllCall("DeleteDC", "Ptr", mem)
        DllCall("ReleaseDC", "Ptr", 0, "Ptr", scr)
        if (bgHbm)
            DllCall("DeleteObject", "Ptr", bgHbm)
        bgHbm := nb, bgSw := sw, bgSh := sh, capKey := key
        if (capVis)
            DllCall("ShowWindow", "Ptr", hToast, "Int", 8)   ; SW_SHOWNA
    }

    static hdc := 0, pG := 0, pFill := 0, pRim := 0, pShadow := 0, pInk := 0, pBtn := 0, pIcon := 0
    if (!hdc) {
        hbm := CreateDIBSection(w, h)
        hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
        Gdip_GraphicsFromHDC(hdc, pG)
        Gdip_SetSmoothingMode(pG, 4)
        Gdip_SetTextRenderingHint(pG, 4)   ; grayscale AA so "Working" isn't jaggy on the transparent pill
        pFill   := Gdip_BrushCreateSolid(0xF2FFFFFF)
        pBase   := Gdip_BrushCreateSolid(0xFFF1F5F9)
        pRim    := Gdip_CreatePen(0xFF9CA3AF, 1)
        pShadow := Gdip_BrushCreateSolid(0x18000000)
        pBtn    := Gdip_BrushCreateSolid(0xFF1F2937)
        pIcon   := Gdip_BrushCreateSolid(0xFFFFFFFF)
    }
    Gdip_GraphicsClear(pG, 0x00000000)
    ; soft outer drop shadow, three layers
    Loop, 3 {
        pSh := Gdip_BrushCreateSolid(0x0C000000)
        Gdip_FillRoundedRectangle(pG, pSh, 1 + A_Index, 2 + A_Index, w - 2 - 2 * A_Index, h - 2 - 2 * A_Index, radius)
        Gdip_DeleteBrush(pSh)
    }
    ; milky frosted-white body and neutral-grey hairline
    Gdip_FillRoundedRectangle(pG, pFill, 1, 1, w - 2, h - 2, radius - 1)
    Gdip_DrawRoundedRectangle(pG, pRim, 1.5, 1.5, w - 3, h - 3, radius - 1.5)

    ; "Working" in muted charcoal, regular weight, snug left padding
    Gdip_DrawText(pG, "Working", 13, 0, 90, h, "Segoe UI", 14, 0xFF000000, false, false)
    p := Mod(A_TickCount, 1800) / 1800.0
    bx := -40 + p * (w + 80)
    DllCall("gdiplus\GdipSetClipRect", "Ptr", pG, "Float", bx - 12, "Float", 0, "Float", 24, "Float", h, "Int", 0)
    Gdip_DrawText(pG, "Working", 13, 0, 90, h, "Segoe UI", 14, 0x55FFFFFF, false, false)
    DllCall("gdiplus\GdipResetClip", "Ptr", pG)

    ; dark-charcoal Stop circle with a white rounded square, hugging the right edge
    cx := w - 19, cy := h / 2
    Gdip_FillEllipse(pG, pBtn, cx - 11, cy - 11, 22, 22)
    Gdip_FillRoundedRectangle(pG, pIcon, cx - 4, cy - 4, 8, 8, 2)

    static dStart := 0
    vis := DllCall("IsWindowVisible", "Ptr", hToast)
    if (!vis)
        dStart := A_TickCount
    dA := Min(255, Round((A_TickCount - dStart) / 160.0 * 255))
    UpdateLayeredWindow(hToast, hdc, tx, ty + Round((1 - dA / 255.0) * 8), w, h, dA)
    if (!vis) {
        Gui, Toast:Show, NA
    }
    UI_CmdOnTop()
    ; keep the orb in front of the pill (SWP_NOMOVE|NOSIZE|NOACTIVATE, HWND_TOPMOST)
    DllCall("SetWindowPos", "Ptr", hOrb, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0013)
}

; The toast window is click-through (+E0x20) except while the Working pill is up.
UI_ToastClickable(on) {
    global hToast
    if (!hToast)
        return
    ex := DllCall("GetWindowLong", "Ptr", hToast, "Int", -20, "UInt")
    nx := on ? (ex & ~0x20) : (ex | 0x20)
    if (nx != ex)
        DllCall("SetWindowLong", "Ptr", hToast, "Int", -20, "UInt", nx)
}

UI_HideToast() {
    global hToast, g_ToastHideTick, g_StreamActive, g_StreamText, g_StreamCustomPos
    global g_ShowDots
    g_StreamActive := false, g_StreamText := "", g_StreamCustomPos := false
    g_ShowDots := false
UI_ToastClickable(false)
    g_ToastHideTick := 0
    Gui, Toast:Hide
    UI_ToastFree()
}

UI_ToastFree() {
    global g_ToastHdc, g_ToastBmp, g_ToastObm
    if (g_ToastHdc) {
        DllCall("SelectObject", "Ptr", g_ToastHdc, "Ptr", g_ToastObm)
        DllCall("DeleteObject", "Ptr", g_ToastBmp)
        DllCall("DeleteDC", "Ptr", g_ToastHdc)
        g_ToastHdc := 0
    }
}

UI_InitCursor() {
    global hCursor, hRipple
    Gui, Cursor:New, +AlwaysOnTop -Caption +ToolWindow +E0x80000 +E0x20 +E0x08000000 +HwndhCursor
    Gui, Cursor:Show, x0 y0 w64 h64 Hide
    Gui, Ripple:New, +AlwaysOnTop -Caption +ToolWindow +E0x80000 +E0x20 +E0x08000000 +HwndhRipple
    Gui, Ripple:Show, x0 y0 w64 h64 Hide
    UI_RenderCursor(false)
}

UI_RenderCursor(clickPulse := false) {
    global g_CursorAlpha
    global hCursor, hRipple, g_CursorX, g_CursorY, g_CursorClickTick, g_CursorStretch, g_CursorDirX, g_CursorDirY
    global g_RippleX, g_RippleY, g_RippleStart, g_RippleDouble
    static hdc := 0, pGraphics := 0
    s := 64
    if (clickPulse) {
        g_RippleX := g_CursorX
        g_RippleY := g_CursorY
        g_RippleStart := A_TickCount
        g_RippleDouble := (clickPulse = 2)
        g_CursorClickTick := g_RippleStart
        rx := Round(g_RippleX - 32), ry := Round(g_RippleY - 32)
        Gui, Ripple:Show, x%rx% y%ry% w64 h64 NA
        UI_RippleTick()
    }
    if (!hdc) {
        hbm := CreateDIBSection(s, s)
        hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
        Gdip_GraphicsFromHDC(hdc, pGraphics)
        Gdip_SetSmoothingMode(pGraphics, 4)
        Gdip_SetTextRenderingHint(pGraphics, 4)
    }
    Gdip_GraphicsClear(pGraphics, 0x00000000)
    ; draw the rounded triangle cursor, tip anchored at (g_CursorX, g_CursorY)
    UI_DrawArrowGlyph(pGraphics, 18, 18, 0.055, 0xFF000000, 0xFFFFFFFF, 0.9, g_CursorStretch, g_CursorDirX, g_CursorDirY)
    UpdateLayeredWindow(hCursor, hdc, Round(g_CursorX - 18), Round(g_CursorY - 18), s, s, g_CursorAlpha)
}

UI_RippleTick() {
    global hRipple, g_RippleX, g_RippleY, g_RippleStart, g_RippleDouble
    static hdc := 0, pG := 0
    if (!g_RippleStart)
        return
    elapsed := A_TickCount - g_RippleStart
    totalDur := g_RippleDouble ? 790 : 650
    if (elapsed >= totalDur) {
        g_RippleStart := 0
        g_RippleDouble := false
        Gui, Ripple:Hide
        return
    }
    s := 64
    if (!hdc) {
        hbm := CreateDIBSection(s, s)
        hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
        Gdip_GraphicsFromHDC(hdc, pG)
        Gdip_SetSmoothingMode(pG, 4)
    }
    Gdip_GraphicsClear(pG, 0x00000000)
    if (elapsed < 650) {
        rp := elapsed / 650.0
        re := 1 - (1 - rp) ** 3
        rad := 4.0 + re * 16.0
        rAlpha := Round(235 * (1 - rp))
        pRing := Gdip_CreatePen((rAlpha << 24) | 0xFFFFFF, 2.2 - rp * 0.8)
        Gdip_DrawEllipse(pG, pRing, 32 - rad, 32 - rad, rad * 2, rad * 2)
        Gdip_DeletePen(pRing)
    }
    if (g_RippleDouble && elapsed >= 140) {
        rp2 := (elapsed - 140) / 650.0
        re2 := 1 - (1 - rp2) ** 3
        rad2 := 4.0 + re2 * 16.0
        rAlpha2 := Round(235 * (1 - rp2))
        pRing2 := Gdip_CreatePen((rAlpha2 << 24) | 0xFFFFFF, 2.2 - rp2 * 0.8)
        Gdip_DrawEllipse(pG, pRing2, 32 - rad2, 32 - rad2, rad2 * 2, rad2 * 2)
        Gdip_DeletePen(pRing2)
    }
    UpdateLayeredWindow(hRipple, hdc, Round(g_RippleX - 32), Round(g_RippleY - 32), s, s)
}

UI_DrawArrowGlyph(pG, hx, hy, k, fillArgb, edgeArgb, edgeW, sx := 0, dx := 0, dy := 0) {
    ; Rounded arrow, tip up-left. Points are reference-image pixels; (377,241) is the tip -> (hx,hy).
    ; sx / (dx,dy): velocity stretch along motion direction, anchored at the tip.
    static segs := [[450,233, 544,263, 639,294, 733,324], [733,324, 758,333, 773,356, 773,383]
        , [773,383, 773,411, 756,434, 729,443], [729,443, 700,452, 670,461, 641,470]
        , [641,470, 625,475, 613,488, 608,504], [608,504, 599,533, 590,561, 581,590]
        , [581,590, 572,618, 548,637, 519,637], [519,637, 491,637, 467,621, 457,595]
        , [457,595, 427,505, 397,415, 367,325], [367,325, 364,316, 363,307, 363,298]
        , [363,298, 363,258, 394,227, 433,227], [433,227, 439,227, 445,231, 450,233]]
    front := 0
    for i, seg in segs
        front := Max(front, ((seg[1] - 377) * dx + (seg[2] - 241) * dy) * k)
    path := 0
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", path)
    for i, seg in segs {
        p := []
        Loop, 4 {
            vx := (seg[2 * A_Index - 1] - 377) * k, vy := (seg[2 * A_Index] - 241) * k
            along := vx * dx + vy * dy, side := vy * dx - vx * dy
            t := (along - front) * sx, q := -side * sx * 0.4
            p.Push(hx + vx + t * dx - q * dy, hy + vy + t * dy + q * dx)
        }
        DllCall("gdiplus\GdipAddPathBezier", "Ptr", path, "Float", p[1], "Float", p[2], "Float", p[3], "Float", p[4]
            , "Float", p[5], "Float", p[6], "Float", p[7], "Float", p[8])
    }
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)
    pFill := Gdip_BrushCreateSolid(fillArgb)
    DllCall("gdiplus\GdipFillPath", "Ptr", pG, "Ptr", pFill, "Ptr", path)
    Gdip_DeleteBrush(pFill)
    pPen := Gdip_CreatePen(edgeArgb, edgeW)
    DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", pPen, "Int", 2)
    DllCall("gdiplus\GdipDrawPath", "Ptr", pG, "Ptr", pPen, "Ptr", path)
    Gdip_DeletePen(pPen)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)
}
UI_MoveCursorSmooth(targetX, targetY, durationMs := 35, doClick := true) {
    global g_MoveOmega
    global hCursor, g_CursorX, g_CursorY, g_CursorVisible, g_Abort, g_RealCursorHidden, g_ExpMouseX, g_ExpMouseY, FAST_MODE, g_CursorStretch, g_CursorDirX, g_CursorDirY, g_SysCursorSwapped, g_MouseWatchLastX, g_MouseWatchLastY, g_OrbX, g_OrbY, g_OrbSize
    MouseGetPos, g_ExpMouseX, g_ExpMouseY
    g_CursorStretch := 0
    if (!g_CursorVisible) {
        g_CursorX := Round(g_OrbX + g_OrbSize / 2)
        g_CursorY := Round(g_OrbY + g_OrbSize / 2)
        g_CursorVisible := true
        g_CursorAlpha := 255
        Gui, Cursor:Show, x%g_CursorX% y%g_CursorY% w64 h64 NA
        DllCall("SetWindowPos", "Ptr", hCursor, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0013)   ; back above the orb
    }
    ; swap the real pointer for a blank one while the virtual cursor is shown
    if (!g_SysCursorSwapped) {
        g_RealCursorHidden := true
        Cursor_HideReal()
        BlockInput, MouseMove   ; lock the physical mouse (F12 stops and unlocks)
        g_MouseWatchLastX := "", g_MouseWatchLastY := ""   ; let the watcher re-baseline
    }
    if (!FAST_MODE && durationMs > 0) {
        vx := 0.0, vy := 0.0, tPrev := A_TickCount, tStart := A_TickCount
        Loop {
            if (g_Abort)
                return
            now := A_TickCount
            dt := Min(0.033, (now - tPrev) / 1000.0), tPrev := now
            if (dt <= 0)
                dt := 0.004
            Spring_Step(g_CursorX, vx, targetX, dt, g_MoveOmega)   ; critically damped, omega 34 (faster settle)
            Spring_Step(g_CursorY, vy, targetY, dt, g_MoveOmega)
            speed := Sqrt(vx * vx + vy * vy)
            g_CursorStretch := Min(0.50, speed / 4500.0)
            if (speed > 40)
                g_CursorDirX := vx / speed, g_CursorDirY := vy / speed
            UI_RenderCursor(false)
            UI_PumpTick()
            if ((Abs(g_CursorX - targetX) < 1.0 && Abs(g_CursorY - targetY) < 1.0 && Abs(vx) + Abs(vy) < 30) || now - tStart > 700)
                break
            Sleep, 4
        }
    }
    g_CursorX := targetX
    g_CursorY := targetY
    g_CursorStretch := 0
    if (doClick) {
        UI_RenderCursor(doClick)
        if (!FAST_MODE)
            Sleep, 8
    }
    UI_RenderCursor(false)
    g_ExpMouseX := targetX, g_ExpMouseY := targetY
}

; Chain done: unlock the physical mouse; Mouse_Watch restores the real cursor once it moves.
Cursor_Release() {
    global g_SysCursorSwapped, g_CursorFree, g_FreeX, g_FreeY
    if (!g_SysCursorSwapped)
        return
    MouseGetPos, g_FreeX, g_FreeY
    g_CursorFree := true
    BlockInput, MouseMoveOff
}

; Agent acts again: lock and blank the real cursor, and put it back where the agent left it.
Cursor_Retake() {
    global g_CursorFree, g_FreeX, g_FreeY, g_RealCursorHidden
    if (!g_CursorFree)
        return
    g_CursorFree := false
    BlockInput, MouseMove
    MouseMove, %g_FreeX%, %g_FreeY%, 0
    Cursor_HideReal()
    g_RealCursorHidden := true
}

; Swap the system arrow/IBeam/hand/etc. cursors for a fully transparent one. Unlike ShowCursor,
; this hides the real pointer over every window, not only over this script's input thread.
Cursor_HideReal() {
    global g_SysCursorSwapped, g_BlankCursor
    if (g_SysCursorSwapped)
        return
    if (!g_BlankCursor) {
        VarSetCapacity(andM, 128, 0xFF)
        VarSetCapacity(xorM, 128, 0)
        g_BlankCursor := DllCall("CreateCursor", "Ptr", 0, "Int", 0, "Int", 0, "Int", 32, "Int", 32, "Ptr", &andM, "Ptr", &xorM, "Ptr")
    }
    ids := [32512, 32513, 32514, 32515, 32516, 32642, 32643, 32644, 32645, 32646, 32648, 32649, 32650, 32651]
    for i, id in ids {
        h := DllCall("CopyImage", "Ptr", g_BlankCursor, "UInt", 2, "Int", 0, "Int", 0, "UInt", 0, "Ptr")
        DllCall("SetSystemCursor", "Ptr", h, "UInt", id)
    }
    g_SysCursorSwapped := true
}

Cursor_Reblank() {
    global g_SysCursorSwapped
    g_SysCursorSwapped := false
    Cursor_HideReal()
}

Cursor_RestoreReal() {
    global g_SysCursorSwapped
    if (!g_SysCursorSwapped)
        return
    g_SysCursorSwapped := false
    DllCall("SystemParametersInfo", "UInt", 0x57, "UInt", 0, "Ptr", 0, "UInt", 0)   ; SPI_SETCURSORS: reload user scheme
}

UI_HideCursor() {
    global g_CursorFree
    global hCursor, g_CursorVisible, g_RealCursorHidden, g_MouseWatchLastX, g_MouseWatchLastY
    global g_CursorX, g_CursorY, g_CursorStretch, g_CursorDirX, g_CursorDirY, g_OrbX, g_OrbY, g_OrbSize, FAST_MODE
    ; unlock the user's real mouse immediately so input is never blocked during the return glide
    Cursor_RestoreReal()
    BlockInput, MouseMoveOff
    g_RealCursorHidden := false
    g_CursorFree := false
    g_MouseWatchLastX := "", g_MouseWatchLastY := ""
    if (g_CursorVisible)
        Cursor_Retreat()
    g_CursorStretch := 0
    g_CursorVisible := false
    Gui, Cursor:Hide
    g_CursorAlpha := 255
    UI_RenderOrb()
}

; Return glide: the cursor swings in from below, slides OVER the orb and hands off to the orb's own arrow.
Cursor_Retreat() {
    global hCursor, hOrb, g_CursorX, g_CursorY, g_CursorVisible, g_CursorAlpha, g_CursorStretch, g_CursorDirX, g_CursorDirY, g_OrbX, g_OrbY, g_OrbSize, FAST_MODE
    ; orb first, then the cursor above it (NOSIZE|NOMOVE|NOACTIVATE, topmost)
    DllCall("SetWindowPos", "Ptr", hOrb, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0013)
    DllCall("SetWindowPos", "Ptr", hCursor, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0013)
    x0 := g_CursorX, y0 := g_CursorY, lastX := x0, lastY := y0
    dist := Sqrt((g_OrbX + g_OrbSize / 2 - x0) ** 2 + (g_OrbY + g_OrbSize / 2 - y0) ** 2)
    dur := FAST_MODE ? 220 : Max(320, Min(560, 280 + dist * 0.2))
    bend := Min(g_OrbSize * 1.3, dist * 0.45)
    tStart := A_TickCount
    Loop {
        p := Min(1.0, (A_TickCount - tStart) / dur)
        e := p < 0.5 ? 4 * p ** 3 : 1 - (2 - 2 * p) ** 3 / 2   ; ease in-out
        tx := g_OrbX + g_OrbSize / 2 - 8, ty := g_OrbY + g_OrbSize / 2 - 8   ; tip of the orb's own arrow
        g_CursorX := (1 - e) ** 2 * x0 + 2 * (1 - e) * e * tx + e * e * tx
        g_CursorY := (1 - e) ** 2 * y0 + 2 * (1 - e) * e * (ty + bend) + e * e * ty
        dx := g_CursorX - lastX, dy := g_CursorY - lastY, step := Sqrt(dx * dx + dy * dy)
        lastX := g_CursorX, lastY := g_CursorY
        g_CursorStretch := Min(0.40, step / 60.0)
        if (step > 0.5)
            g_CursorDirX := dx / step, g_CursorDirY := dy / step
        left := Sqrt((tx - g_CursorX) ** 2 + (ty - g_CursorY) ** 2)
        g_CursorAlpha := Round(255 * Min(1.0, left / (g_OrbSize * 0.35)))
        if (p > 0.5 && left < g_OrbSize * 0.45)
            g_CursorVisible := false   ; it is over the orb: cross-fade into the orb's arrow
        UI_RenderCursor(false)
        UI_RenderOrb()
        UI_PumpTick()
        DllCall("SetWindowPos", "Ptr", hCursor, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0013)   ; the tick may raise the orb
        if (p >= 1)
            break
        Sleep, 8
    }
}


; our own overlays must never appear in the blur backdrop
UI_ExcludeFromCapture(h) {
    if (h)
        DllCall("SetWindowDisplayAffinity", "Ptr", h, "UInt", 0x11)   ; WDA_EXCLUDEFROMCAPTURE
}

UI_Prewarm() {
    global hCmdBg, hCmd, g_CmdX, g_CmdY, g_CmdW, g_CmdH
    ; Pay all first-use costs (GDI+, DirectWrite, window creation, edit focus) at launch, invisibly
    UI_DWInit()
    UI_DWMeasure("Hello", 680, 15)
    w := 600, h := 56
    g_CmdX := -32000, g_CmdY := -32000, g_CmdW := w, g_CmdH := h
    Gui, CmdBg:Show, x-32000 y-32000 w%w% h%h% NA
    UI_RenderCmdBg(-32000, -32000, w, h)
    UI_ExcludeFromCapture(hOrb)
    UI_ExcludeFromCapture(hToast)
    UI_ExcludeFromCapture(hCursor)
    UI_ExcludeFromCapture(hRipple)
    Gui, Cmd:Show, x-32000 y-32000 w%w% h%h% NA
    Gui, Cmd:Hide
    Gui, CmdBg:Hide
}

; shrink the screen under the pill 14x, then scale it back up = cheap blur
Glass_Backdrop(pG, x, y, w, h) {
    static full := 160   ; 160 = tallest pill
    sw := w // 14, sh := full // 14
    scr := DllCall("GetDC", "Ptr", 0, "Ptr")
    mem := DllCall("CreateCompatibleDC", "Ptr", scr, "Ptr")
    hbm := DllCall("CreateCompatibleBitmap", "Ptr", scr, "Int", sw, "Int", sh, "Ptr")   ; fresh capture every draw
    obm := DllCall("SelectObject", "Ptr", mem, "Ptr", hbm, "Ptr")
    DllCall("SetStretchBltMode", "Ptr", mem, "Int", 4)   ; HALFTONE
    DllCall("StretchBlt", "Ptr", mem, "Int", 0, "Int", 0, "Int", sw, "Int", sh, "Ptr", scr, "Int", x, "Int", y, "Int", w, "Int", full, "UInt", 0x00CC0020)
    DllCall("SelectObject", "Ptr", mem, "Ptr", obm)
    Glass_Draw(pG, hbm, sw, sh, w, full)
    DllCall("DeleteObject", "Ptr", hbm)
    DllCall("DeleteDC", "Ptr", mem)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", scr)
}

Glass_Draw(pG, hbm, sw, sh, w, h) {
    pBmp := 0
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hbm, "Ptr", 0, "Ptr*", pBmp)
    DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", pG, "Int", 7)
    DllCall("gdiplus\GdipDrawImageRectRect", "Ptr", pG, "Ptr", pBmp, "Float", -14, "Float", -14, "Float", w + 28, "Float", h + 28
        , "Float", 0, "Float", 0, "Float", sw, "Float", sh, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", pBmp)
}

UI_RenderCmdBg(x, y, w, h) {
    wasCritical := A_IsCritical
    Critical
    global hCmdBg, g_CmdBgHdc, g_CmdBgBmp, g_CmdAlpha, g_Buf, g_Ghost, g_GhostT, g_Loading, g_Paused
    if (g_CmdBgHdc) {
        DllCall("DeleteDC", "Ptr", g_CmdBgHdc)
        DllCall("DeleteObject", "Ptr", g_CmdBgBmp)
    }
    hbm := CreateDIBSection(w, h)
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    obm := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
    g_CmdBgHdc := hdc, g_CmdBgBmp := hbm
    Gdip_GraphicsFromHDC(hdc, pGraphics)
    Gdip_SetSmoothingMode(pGraphics, 4)
    Gdip_SetTextRenderingHint(pGraphics, 5)
    Gdip_GraphicsClear(pGraphics, 0x00000000)

    r := Min(21, h // 2)
    focused := !g_Paused
    ; soft ambient drop shadow
    Loop, 2 {
        pSh := Gdip_BrushCreateSolid(0x0D000000)
        Gdip_FillRoundedRectangle(pGraphics, pSh, 1 + A_Index, 2 + A_Index, w - 2 - 2 * A_Index, h - 2 - 2 * A_Index, r)
        Gdip_DeleteBrush(pSh)
    }
    pBase := Gdip_BrushCreateSolid(0xF7F8FAFC)
    Gdip_FillRoundedRectangle(pGraphics, pBase, 1.5, 1.5, w - 3, h - 3, r - 1)
    Gdip_DeleteBrush(pBase)
    ; crisp medium-grey outline when focused, light hairline when unfocused
    pRim := Gdip_CreatePen(focused ? 0xFF6B7280 : 0xFFD4D4D8, focused ? 1.5 : 1.0)
    Gdip_DrawRoundedRectangle(pGraphics, pRim, 1.5, 1.5, w - 3, h - 3, r - 1)
    Gdip_DeletePen(pRim)

    global g_GhostOff, g_SelAll, g_CaretOn, hCmdEdit
    fPx := 11.5 * A_ScreenDPI / 72.0
    textOff := g_GhostOff + 0
    tx := 18 + textOff
    tw := Max(10, w - 58 - textOff)
    boxY := 9, boxH := Max(18, h - 18)

    ; ghost text from Execute-as-you-type
    if (g_Ghost != "") {
        ga := Round(200 * Max(0, 1 - (A_TickCount - g_GhostT) / 450))
        if (ga > 0)
            Gdip_DrawTextExact(pGraphics, g_Ghost, 18, 0, w - 58, h, "Segoe UI", fPx, (ga << 24) | 0x1F2937)
    }

    ; placeholder when empty
    if (g_Buf = "" && g_Ghost = "") {
        ph := g_Loading ? "Loading…" : "Control computer"
        Gdip_DrawTextExact(pGraphics, ph, 18, 0, w - 60, h, "Segoe UI", fPx, 0xFF6B7280)
    }

    ; clip all typed text, selection, and caret to the inner text field
    DllCall("gdiplus\GdipSetClipRect", "Ptr", pGraphics, "Float", tx - 4, "Float", 5.0, "Float", tw + 8, "Float", h - 10.0, "Int", 0)

    lineH := 19.0
    vLines := Gdip_WrapLines(pGraphics, g_Buf, "Segoe UI", fPx, tw)
    totalLines := vLines.Length()
    visLines := Max(1, Min(6, Round((h - 18) / lineH)))
    scrollLines := Max(0, totalLines - visLines)
    shownCount := Min(totalLines, visLines)
    topPad := (shownCount <= 1) ? ((h - lineH) / 2.0) : ((h - shownCount * lineH) / 2.0)
    startY := topPad - scrollLines * lineH

    if (g_Buf != "") {
        isSel := (g_SelAll && !g_Paused)
        if (isSel)
            pSel := Gdip_BrushCreateSolid(0xFF27272A)
        for idx, lnObj in vLines {
            ly := startY + (idx - 1) * lineH
            if (ly + lineH < 5 || ly > h - 5)
                continue
            if (isSel && lnObj.w > 0)
                Gdip_FillRoundedRectangle(pGraphics, pSel, tx - 3, ly, Min(tw + 6, lnObj.w + 6), lineH, 5)
            if (lnObj.txt != "")
                Gdip_DrawTextExact(pGraphics, lnObj.txt, tx, ly, tw + 20, lineH, "Segoe UI", fPx, isSel ? 0xFFFFFFFF : 0xFF1F2937, 1)
        }
        if (isSel)
            Gdip_DeleteBrush(pSel)

        if (totalLines = 1 && SubStr("/settings", 1, StrLen(g_Buf)) = Format("{:L}", g_Buf)) {
            rem := SubStr("/settings", StrLen(g_Buf) + 1)
            bufW := vLines[1].w
            Gdip_DrawTextExact(pGraphics, rem, tx + bufW, startY, Max(1, tw - bufW), lineH, "Segoe UI", fPx, 0x886B7280, 1)
        }
    }

    ; blinking caret at the end of the last visual line (or at start when empty)
    if (g_CaretOn && !g_SelAll && !g_Paused && DllCall("GetFocus", "Ptr") = hCmdEdit) {
        lastIdx := Max(1, totalLines)
        lastW := totalLines ? vLines[lastIdx].w : 0
        cyCaret := startY + (lastIdx - 1) * lineH
        ; if the last line fills tw completely, scroll horizontally by the overflow so the caret stays visible
        hShift := (lastW > tw - 2) ? (lastW - (tw - 2)) : 0
        if (hShift > 0 && totalLines > 0) {
            ; redraw the last line shifted left so horizontal typing past width scrolls smoothly
            pMask := Gdip_BrushCreateSolid(0xF7F8FAFC)
            DllCall("gdiplus\GdipFillRectangle", "Ptr", pGraphics, "Ptr", pMask, "Float", tx - 3, "Float", cyCaret, "Float", tw + 6, "Float", lineH)
            Gdip_DeleteBrush(pMask)
            Gdip_DrawTextExact(pGraphics, vLines[lastIdx].txt, tx - hShift, cyCaret, lastW + 20, lineH, "Segoe UI", fPx, 0xFF1F2937, 1)
        }
        cxCaret := Min(tx + lastW - hShift, tx + tw - 2)
        pCar := Gdip_BrushCreateSolid(0xFF111827)
        DllCall("gdiplus\GdipFillRectangle", "Ptr", pGraphics, "Ptr", pCar, "Float", cxCaret, "Float", cyCaret, "Float", 1.3, "Float", lineH)
        Gdip_DeleteBrush(pCar)
    }

    DllCall("gdiplus\GdipResetClip", "Ptr", pGraphics)

    ; right icon: clickable mic when empty, crisp vector upward-arrow Send button when text is typed
    cx := w - 21, cy := h / 2.0
    if (g_Buf = "") {
        pMic := Gdip_CreatePen(0xFF6B7280, 1.35)
        Gdip_DrawRoundedRectangle(pGraphics, pMic, cx - 2.3, cy - 6.8, 4.6, 8.4, 2.3)
        DllCall("gdiplus\GdipDrawArc", "Ptr", pGraphics, "Ptr", pMic, "Float", cx - 4.6, "Float", cy - 3.3, "Float", 9.2, "Float", 7.6, "Float", 0, "Float", 180)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pGraphics, "Ptr", pMic, "Float", cx, "Float", cy + 4.3, "Float", cx, "Float", cy + 6.8)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pGraphics, "Ptr", pMic, "Float", cx - 2.6, "Float", cy + 6.8, "Float", cx + 2.6, "Float", cy + 6.8)
        Gdip_DeletePen(pMic)
    } else {
        pBtn := Gdip_BrushCreateSolid(0xFF18181B)
        Gdip_FillEllipse(pGraphics, pBtn, cx - 12, cy - 12, 24, 24)
        Gdip_DeleteBrush(pBtn)
        pArr := Gdip_CreatePen(0xFFFFFFFF, 1.8)
        DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pArr, "Int", 2)
        DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pArr, "Int", 2)
        DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", pArr, "Int", 2)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pGraphics, "Ptr", pArr, "Float", cx, "Float", cy + 4.8, "Float", cx, "Float", cy - 4.8)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pGraphics, "Ptr", pArr, "Float", cx - 4.0, "Float", cy - 1.0, "Float", cx, "Float", cy - 5.0)
        DllCall("gdiplus\GdipDrawLine", "Ptr", pGraphics, "Ptr", pArr, "Float", cx + 4.0, "Float", cy - 1.0, "Float", cx, "Float", cy - 5.0)
        Gdip_DeletePen(pArr)
    }

    UpdateLayeredWindow(hCmdBg, hdc, x, y, w, h, g_CmdAlpha)
    Gdip_DeleteGraphics(pGraphics)
    Critical, %wasCritical%
}

UI_MeasureEditTextW(str) {
    global hCmdEdit
    if (!hCmdEdit || str = "")
        return 0
    hdc := DllCall("GetDC", "Ptr", hCmdEdit, "Ptr")
    font := DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
    old := DllCall("SelectObject", "Ptr", hdc, "Ptr", font, "Ptr")
    VarSetCapacity(sz, 8, 0)
    DllCall("GetTextExtentPoint32W", "Ptr", hdc, "WStr", str, "Int", StrLen(str), "Ptr", &sz)
    DllCall("SelectObject", "Ptr", hdc, "Ptr", old)
    DllCall("ReleaseDC", "Ptr", hCmdEdit, "Ptr", hdc)
    return NumGet(sz, 0, "Int")
}

UI_CmdApplyAlpha(a) {
    global hCmdBg, g_CmdBgHdc, g_CmdX, g_CmdY, g_CmdW, g_CmdH
    if (!g_CmdBgHdc)
        return
    UpdateLayeredWindow(hCmdBg, g_CmdBgHdc, g_CmdX, g_CmdY, g_CmdW, g_CmdH, a)
}

UI_CmdFadeTo(target, dur) {
    global g_CmdAlpha, g_CmdFadeFrom, g_CmdFadeTo, g_CmdFadeStart, g_CmdFadeDur
    g_CmdFadeFrom := g_CmdAlpha
    g_CmdFadeTo := target
    g_CmdFadeStart := A_TickCount
    g_CmdFadeDur := dur
}

UI_CmdFadeStep() {
    global g_CmdAlpha, g_CmdFadeFrom, g_CmdFadeTo, g_CmdFadeStart, g_CmdFadeDur, g_CmdOpen
    if (g_CmdFadeDur <= 0)
        return
    p := (A_TickCount - g_CmdFadeStart) / g_CmdFadeDur
    if (p >= 1) {
        p := 1
        g_CmdFadeDur := 0
    }
    e := p * p * (3 - 2 * p)
    g_CmdAlpha := Round(g_CmdFadeFrom + (g_CmdFadeTo - g_CmdFadeFrom) * e)
    UI_CmdApplyAlpha(g_CmdAlpha)
    if (p >= 1 && g_CmdAlpha <= 0 && !g_CmdOpen) {
        Gui, Cmd:Hide
        Gui, CmdBg:Hide
    }
}

; A toast or card shown while the pill is up lands on top of it: put the pill (then the orb) back in front.
UI_CmdOnTop() {
    global hCmdBg, hCmd, hOrb, g_CmdOpen, g_CmdAlpha
    if (!g_CmdOpen && g_CmdAlpha <= 0)
        return
    for i, h in [hCmdBg, hCmd, hOrb]   ; HWND_TOPMOST, NOSIZE|NOMOVE|NOACTIVATE
        DllCall("SetWindowPos", "Ptr", h, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0013)
}

UI_ToggleCmdBar() {
    global g_CmdOpen, g_Paused
    if (g_CmdOpen)
        UI_HideCmdBar()   ; clicking the orb while the pill is open always closes it
    else
        UI_ShowCmdBar()
}

UI_ShowCmdBar() {
    Critical
    global hCmdBg, hCmd, hCmdEdit, hOrb, hToast, g_CmdOpen, g_TargetHwnd, CmdInput
    UI_HideToast()   ; the bar takes the capsule's place
    global g_CmdAlpha, g_CmdW, g_CmdH, g_CmdClear, g_CmdShownTick, g_CmdWasActive, g_CmdLostSince
    prev := WinExist("A")
    if (prev && prev != hCmd && prev != hCmdBg && prev != hOrb && prev != hToast)
        g_TargetHwnd := prev

    g_CmdOpen := true
    wasHidden := (g_CmdAlpha <= 0)
    if (wasHidden) {
        g_CmdW := 136, g_CmdH := 42
        WinSet, Transparent, 0, ahk_id %hCmd%
    }
    if (g_CmdClear) {
        g_CmdClear := false
        GuiControl, Cmd:, CmdInput,
    }
    global g_KeyTick := A_TickCount   ; holds off heavy background work right after opening
    Chat_Capture(true)
    UI_CmdLayout(g_CmdW, g_CmdH, true)
    if (wasHidden)
        UI_CmdMorphTo(320, 180)
    DllCall("SetWindowPos", "Ptr", hOrb, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x0013)
    WinActivate, ahk_id %hCmd%
    GuiControl, Cmd:Focus, CmdInput
    UI_CmdResize()
    g_CmdShownTick := A_TickCount
    g_CmdWasActive := true
    g_CmdLostSince := 0
    UI_CmdFadeTo(245, 170)
}

UI_HideCmdBar(restoreFocus := false) {
    Chat_Capture(false)
    global hCmdBg, hCmd, g_CmdOpen, g_TargetHwnd
    g_CmdOpen := false
    UI_CmdMorphTo(136, 160)   ; collapse back toward the capsule while fading
    UI_CmdFadeTo(0, 140)
    if (restoreFocus && g_TargetHwnd && WinExist("ahk_id " . g_TargetHwnd))
        WinActivate, ahk_id %g_TargetHwnd%
    global g_Running, g_ShowDots
    if (g_Running && !g_CmdOpen) {   ; task still running: the capsule returns
        g_ShowDots := true
        UI_RenderThinkingDots()
    }
}

; Click-away closes the bar (fade out), keeping its text. 150ms debounce; ignores our own windows and the browser.
Cmd_Refocus() {
    global hCmd, g_CmdWasActive, g_CmdLostSince
    WinActivate, ahk_id %hCmd%
    GuiControl, Cmd:Focus, CmdInput
    g_CmdWasActive := !!WinActive("ahk_id " . hCmd), g_CmdLostSince := 0   ; never auto-close if focus was not regained
}

UI_CmdFocusCheck() {
    global g_CmdOpen, hCmd, hCmdBg, hOrb, hToast, EDGE_HWND
    global g_CmdWasActive, g_CmdShownTick, g_CmdLostSince, g_OrbPress, g_OrbHover
    global g_AgentBusy, g_KeyTick, g_Buf
    if (!g_CmdOpen)
        return
    global g_Loading
    if (g_Loading || g_AgentBusy || A_TickCount - g_KeyTick < 3000) {
        g_CmdLostSince := 0
        return
    }
    ; a browser window can still pop to the front just after loading: take focus back instead of closing
    global g_LoadedTick
    if (g_LoadedTick && A_TickCount - g_LoadedTick < 4000 && !WinActive("ahk_id " . hCmd)) {
        WinGet, actExe, ProcessName, A
        if (actExe = "msedge.exe" || actExe = "chrome.exe") {
            Cmd_Refocus()
            return
        }
    }
    if (WinActive("ahk_id " . hCmd)) {
        g_CmdWasActive := true
        g_CmdLostSince := 0
        return
    }
    if (!g_CmdWasActive || A_TickCount - g_CmdShownTick < 400 || g_OrbPress || g_OrbHover)
        return
    act := WinExist("A")
    if (act = hOrb || act = hToast || act = hCmdBg || (EDGE_HWND && act = EDGE_HWND)) {
        g_CmdLostSince := 0
        return
    }
    if (!g_CmdLostSince) {
        g_CmdLostSince := A_TickCount
        return
    }
    if (A_TickCount - g_CmdLostSince >= 150) {
        g_CmdLostSince := 0
        UI_HideCmdBar(false)
    }
}

UI_CmdDeletePrevWord() {
    global hCmdEdit
    if (!hCmdEdit)
        return
    ; Get current selection/text length via EM_GETSEL and the control text
    ControlGet, txt, Selected,, ahk_id %hCmdEdit%
    ControlGetText, fullTxt,, ahk_id %hCmdEdit%
    ; If there is a selection, just delete it
    if (txt != "") {
        DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x0303, "Ptr", 0, "Ptr", 0)
        return
    }
    ; Find caret position
    pos := 0
    VarSetCapacity(sel, 8, 0)
    DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x00B0, "Ptr", 0, "Ptr", &sel)   ; EM_GETSEL
    startPos := NumGet(sel, 0, "UInt")
    endPos := NumGet(sel, 4, "UInt")
    if (endPos > startPos) {
        DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x0303, "Ptr", 0, "Ptr", 0)
        return
    }
    if (startPos = 0)
        return
    ; EM_GETSEL positions are 0-based; SubStr is 1-based, so index char (p) as SubStr(txt, p+1, 1).
    ; Walk left over trailing spaces, then back to the start of the previous word.
    p := startPos
    while (p > 0 && SubStr(fullTxt, p, 1) = " ")
        p--
    while (p > 0 && SubStr(fullTxt, p, 1) != " " && SubStr(fullTxt, p, 1) != "`t")
        p--
    if (startPos - p <= 0)
        return
    ; Select [p, startPos) and delete via WM_CLEAR so it always targets the Edit control
    DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x00B1, "Ptr", p, "Ptr", startPos)   ; EM_SETSEL
    DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x0303, "Ptr", 0, "Ptr", 0)         ; WM_CLEAR
}
UI_CmdInsertNewline() {
    global hCmdEdit
    if (!hCmdEdit)
        return
    nl := "`r`n"
    DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x00C2, "Ptr", 1, "Str", nl)   ; EM_REPLACESEL at caret
    UI_CmdResize()
}

UI_CmdResize() {
    global g_Buf, g_CmdW, g_CmdH, g_CmdOpen, g_CmdAlpha, g_GhostOff
    fPx := 11.5 * A_ScreenDPI / 72.0
    tw := Max(10, g_CmdW - 58 - (g_GhostOff + 0))
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    Gdip_GraphicsFromHDC(hdc, pG)
    lines := Gdip_WrapLines(pG, g_Buf, "Segoe UI", fPx, tw).Length()
    Gdip_DeleteGraphics(pG)
    DllCall("DeleteDC", "Ptr", hdc)
    if (lines > 6)
        lines := 6
    if (lines < 1)
        lines := 1
    newH := 42 + (lines - 1) * 19
    if (newH != g_CmdH)
        UI_CmdLayout(g_CmdW, newH, g_CmdOpen || g_CmdAlpha > 0)
}

; Docks the bar directly under the orb and lays out both windows + the capsule.
UI_CmdLayout(w, h, show := true) {
    global hCmdBg, hCmd, hCmdEdit, CmdInput, g_CmdX, g_CmdY, g_CmdW, g_CmdH, g_OrbX, g_OrbY, g_OrbSize
    UI_ToastPos(w, h, x, y, g_OrbX, g_OrbY)
    y := g_OrbY + g_OrbSize - 18
    g_CmdX := x, g_CmdY := y, g_CmdW := w, g_CmdH := h
    ew := w - 60, eh := h - 18
    GuiControl, Cmd:Move, CmdInput, x18 y9 w%ew% h%eh%
    Cmd_Wipe()
    if (show) {
        Gui, CmdBg:Show, x%x% y%y% w%w% h%h% NA
        Gui, Cmd:Show, x%x% y%y% w%w% h%h% NA
    }
    UI_RenderCmdBg(x, y, w, h)
}

UI_CmdMorphTo(to, dur) {
    global g_CmdW, g_CmdMorphTo, g_CmdMorphPos, g_CmdMorphVel, g_CmdMorphDur, g_CmdMorphTick
    if (!g_CmdMorphDur) {
        g_CmdMorphPos := g_CmdW, g_CmdMorphVel := 0.0   ; start from rest at the current width
        g_CmdMorphTick := A_TickCount
    }
    g_CmdMorphTo := to, g_CmdMorphDur := 1   ; dur is no longer a timer: the spring settles on its own
}

; Critically damped spring width morph (omega 16, zeta 1: no overshoot)
UI_CmdMorphStep() {
    global g_CmdOpen, g_CmdAlpha, g_CmdW, g_CmdH, g_CmdMorphTo, g_CmdMorphPos, g_CmdMorphVel, g_CmdMorphDur, g_CmdMorphTick
    if (!g_CmdMorphDur)
        return
    if (!g_CmdOpen && g_CmdAlpha <= 0) {
        g_CmdMorphDur := 0
        return
    }
    now := A_TickCount
    dt := Min(0.033, (now - g_CmdMorphTick) / 1000.0), g_CmdMorphTick := now
    if (dt <= 0)
        dt := 0.004
    Spring_Step(g_CmdMorphPos, g_CmdMorphVel, g_CmdMorphTo, dt, 16)
    if (Abs(g_CmdMorphPos - g_CmdMorphTo) < 0.3 && Abs(g_CmdMorphVel) < 2) {
        g_CmdMorphPos := g_CmdMorphTo, g_CmdMorphVel := 0.0, g_CmdMorphDur := 0
    }
    w := Round(g_CmdMorphPos)
    if (w != g_CmdW)
        UI_CmdLayout(w, g_CmdH, true)
}

; One critically damped spring step: a = w^2 (target - x) - 2 w v  (zeta = 1)
Spring_Step(ByRef x, ByRef v, target, dt, omega) {
    n := Ceil(dt / 0.008), h := dt / n   ; substeps: a large frame dt makes Euler diverge (shaking cursor)
    Loop, %n% {
        v += (omega * omega * (target - x) - 2 * omega * v) * h
        x += v * h
    }
}

; Keeps the bar docked under the orb while it is dragged or snapped.
UI_CmdFollowOrb() {
    static lastX := -1, lastY := -1
    global g_CmdOpen, g_OrbX, g_OrbY, g_CmdW, g_CmdH, g_CmdAlpha
    if (!g_CmdOpen && g_CmdAlpha <= 0)
        return
    if (g_OrbX = lastX && g_OrbY = lastY)
        return
    lastX := g_OrbX, lastY := g_OrbY
    UI_CmdLayout(g_CmdW, g_CmdH, true)
}

UI_Tick:
    tkNow := A_TickCount
    if (tkLastDots = "")
        tkLastDots := 0
    ; freeze the toast auto-hide countdown while the orb is dragged or snapping
    if (g_OrbDragging || g_OrbSnap) {
        if (g_ToastHideTick > 0)
            g_ToastHideTick += (tkNow - g_ToastFreezeLast)
        g_ToastFreezeLast := tkNow
    } else {
        g_ToastFreezeLast := tkNow
    }
    if (g_AgentState != g_TkLastState) {
        g_TkLastState := g_AgentState
        g_TkBoostUntil := tkNow + 900
    }
    UI_OrbHoverStep()
    if (orbCost = "")
        orbCost := 0
    typing := g_CmdOpen && tkNow - g_KeyTick < 600   ; typing has priority over orb animation
    if (tkNow - g_LastOrbFrame >= (typing ? 150 : (g_AgentState != "idle" || g_VoiceOn || tkNow < g_TkBoostUntil) ? 16 : 33) + orbCost * 2) {
        g_LastOrbFrame := tkNow
        UI_RenderOrb()
        orbCost := A_TickCount - tkNow   ; slow PC: draw the orb less often
    }
    UI_OrbSnapStep()
    Board_Tick()
    UI_CmdMorphStep()
    UI_CmdFollowOrb()
    UI_CmdFocusCheck()
    UI_CmdFadeStep()
    if (g_ShowDots && (g_AgentState = "thinking" || g_AgentState = "acting") && tkNow - tkLastDots >= 16) {
        tkLastDots := tkNow
        g_DotPhase := Mod(tkNow / 1000.0 * 5.2, 6.28318)
        UI_RenderThinkingDots()
    }
    UI_StreamTick()
    UI_RippleTick()
    ; Hover over the toast card: pause the auto-hide countdown; resume with a 1.2s grace on leave
    if (g_ToastHdc && !g_ShowDots && g_ToastHideTick > 0) {
        UI_GetCursor(tkMx, tkMy)
        if (tkMx >= g_ToastTX && tkMx <= (g_ToastTX + g_ToastW - g_ToastPadR) && tkMy >= g_ToastTY && tkMy <= (g_ToastTY + g_ToastH)) {
            if (!g_ToastHover) {
                g_ToastHover := true
                g_ToastPausedRemain := Max(1200, g_ToastHideTick - tkNow)
                UpdateLayeredWindow(hToast, g_ToastHdc, g_ToastTX, g_ToastTY, g_ToastW, g_ToastH, 255)
            }
            g_ToastHideTick := tkNow + g_ToastPausedRemain
        } else if (g_ToastHover) {
            g_ToastHover := false
            g_ToastHideTick := tkNow + Max(1200, g_ToastPausedRemain)
        }
    } else {
        g_ToastHover := false
    }
    if (g_ToastHdc && !g_ShowDots && g_ToastHideTick > 0 && !g_ToastHover) {
        tkRemain := g_ToastHideTick - tkNow
        if (tkRemain < 260) {
            tkFo := (tkRemain <= 0) ? 0 : tkRemain / 260.0
            UpdateLayeredWindow(hToast, g_ToastHdc, g_ToastTX, g_ToastTY - Round((1 - tkFo) * 6), g_ToastW, g_ToastH, Round(255 * tkFo))
        }
    }
    if (g_ToastHideTick > 0 && tkNow >= g_ToastHideTick && g_AgentState = "idle")
        UI_HideToast()
return

; Repaint the orb/toast without waiting for the 16ms timer (the timer cannot fire
; while this thread is busy in capture/OCR/poll loops). Cheap and reentrant-safe.
UI_PumpTick() {
    global g_LastOrbFrame, g_AgentState, g_TkLastState, g_TkBoostUntil, g_ShowDots, g_DotPhase
    global g_ToastHdc, g_ToastHideTick, g_ToastTX, g_ToastTY, g_ToastW, g_ToastH
    static inPump := false, lastDots := 0
    if (inPump)
        return
    inPump := true
    UI_OrbDragStep()   ; keep drag/snap live while the agent thread is busy
    UI_OrbSnapStep()
    tkNow := A_TickCount
    if (tkNow - g_LastOrbFrame >= 16) {
        g_LastOrbFrame := tkNow
        UI_RenderOrb()
    }
    if (g_ShowDots && (g_AgentState = "thinking" || g_AgentState = "acting") && tkNow - lastDots >= 16) {
        lastDots := tkNow
        g_DotPhase := Mod(tkNow / 1000.0 * 5.2, 6.28318)
        UI_RenderThinkingDots()
    }
    UI_StreamTick()
    UI_RippleTick()
    inPump := false

}
; ============================================================================
; 2. PRIMARY PERCEPTION: NATIVE IUIAutomation COM TREE + DIFF ENGINE
; ============================================================================

UIA_Init() {
    global g_pUIA, g_pWalker
    if (g_pUIA && g_pWalker)
        return true
    try {
        g_pUIA := ComObjCreate("{ff48dba4-60ef-4201-aa87-54103eef594e}", "{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}")
        if (!g_pUIA)
            return false
        ; IUIAutomation::get_ControlViewWalker (vtable index 14)
        hr := DllCall(NumGet(NumGet(g_pUIA + 0) + 14 * A_PtrSize), "Ptr", g_pUIA, "Ptr*", pWalker)
        if (hr != 0 || !pWalker)
            return false
        g_pWalker := pWalker
        return true
    } catch {
        return false
    }
}

UIA_ReadRaw(hwnd) {
    global g_pUIA, g_pWalker, g_UIA_Map
    g_UIA_Map := {}
    if (!hwnd || !UIA_Init())
        return {text: "", count: 0, changed: false}

    ; IUIAutomation::ElementFromHandle (vtable index 6)
    pRoot := 0
    hr := DllCall(NumGet(NumGet(g_pUIA + 0) + 6 * A_PtrSize), "Ptr", g_pUIA, "Ptr", hwnd, "Ptr*", pRoot)
    if (hr != 0 || !pRoot)
        return {text: "", count: 0, changed: false}

    lines := []
    nextId := 1
    global g_SetUiaDepth, g_SetUiaCap
    maxNodes := g_SetUiaCap
    if (!UIA_CollectFast(pRoot, lines, nextId) && nextId <= 1) {
        ; Fallback: classic one-element-at-a-time walk
        g_UIA_Map := {}
        lines := []
        nextId := 1
        UIA_WalkNode(pRoot, 0, g_SetUiaDepth, lines, nextId, maxNodes)
    }
    ObjRelease(pRoot)

    fullText := ""
    for i, line in lines
        fullText .= (i > 1 ? "`n" : "") . line
    return {text: fullText, map: g_UIA_Map, count: nextId - 1}
}

UIA_CaptureTree(hwnd, forceFull := false, tree := "") {
    global g_UIA_Map, g_PrevUITree
    if (!IsObject(tree))
        tree := UIA_ReadRaw(hwnd)
    g_UIA_Map := tree.count ? tree.map : {}
    if (!tree.count)
        return {text: "", count: 0, changed: false}
    fullText := tree.text, nextId := tree.count + 1
    lines := StrSplit(fullText, "`n")

    changed := (fullText != g_PrevUITree)
    isDiff := (!forceFull && g_PrevUITree != "")
    addedText := "", removedCount := 0, removedText := ""
    if (isDiff) {
        prevSet := {}, curSet := {}
        Loop, Parse, g_PrevUITree, `n
            prevSet[A_LoopField] := true
        for i, line in lines
            curSet[line] := true
        for i, line in lines {
            if (!prevSet.HasKey(line))
                addedText .= (addedText != "" ? "`n" : "") . line
        }
        Loop, Parse, g_PrevUITree, `n
        {
            if (A_LoopField != "" && !curSet.HasKey(A_LoopField)) {
                removedCount++
                if (removedCount <= 10) {
                    rp := StrSplit(A_LoopField, "|")
                    removedText .= (removedText != "" ? "; " : "") . rp[2] . " " . SubStr(rp[3], 1, 60)
                }
            }
        }
    }
    g_PrevUITree := fullText
    return {text: fullText, added: addedText, removed: removedCount, removedText: removedText, isDiff: isDiff, count: nextId - 1, changed: changed}
}

; One cross-process call (FindAllBuildCache) fetches every control-view descendant with its
; properties pre-cached; reading them afterwards is in-process and ~10-50x faster than walking.
UIA_FastInit() {
    global g_pUIA, g_pUCache, g_pUCond
    if (g_pUCache && g_pUCond)
        return true
    pCR := 0
    if (DllCall(NumGet(NumGet(g_pUIA + 0) + 20 * A_PtrSize), "Ptr", g_pUIA, "Ptr*", pCR) != 0 || !pCR)   ; CreateCacheRequest
        return false
    for i, pid in [30003, 30005, 30001, 30022, 30045]   ; ControlType, Name, BoundingRectangle, IsOffscreen, Value.Value
        DllCall(NumGet(NumGet(pCR + 0) + 3 * A_PtrSize), "Ptr", pCR, "Int", pid)            ; AddProperty
    DllCall(NumGet(NumGet(pCR + 0) + 11 * A_PtrSize), "Ptr", pCR, "Int", 0)                 ; AutomationElementMode_None (no live refs)
    pCond := 0
    if (DllCall(NumGet(NumGet(g_pUIA + 0) + 18 * A_PtrSize), "Ptr", g_pUIA, "Ptr*", pCond) != 0 || !pCond) {   ; ControlViewCondition
        ObjRelease(pCR)
        return false
    }
    g_pUCache := pCR
    g_pUCond := pCond
    return true
}

UIA_CollectFast(pRoot, ByRef lines, ByRef nextId) {
    global g_pUIA, g_pUCache, g_pUCond, g_UIA_Map, g_SetUiaCap
    if (!UIA_FastInit())
        return false
    pArr := 0
    ; IUIAutomationElement::FindAllBuildCache(TreeScope_Subtree=7, cond, cacheRequest, out array)
    hr := DllCall(NumGet(NumGet(pRoot + 0) + 8 * A_PtrSize), "Ptr", pRoot, "Int", 7, "Ptr", g_pUCond, "Ptr", g_pUCache, "Ptr*", pArr)
    if (hr != 0 || !pArr)
        return false
    len := 0
    DllCall(NumGet(NumGet(pArr + 0) + 3 * A_PtrSize), "Ptr", pArr, "Int*", len)   ; get_Length
    if (len <= 0) {
        ObjRelease(pArr)
        return false
    }
    VarSetCapacity(rc, 16, 0)
    liveReads := 0
    Loop, %len% {
        if (nextId > g_SetUiaCap)
            break
        if (Mod(A_Index, 12) = 0)
            UI_PumpTick()
        pEl := 0
        if (DllCall(NumGet(NumGet(pArr + 0) + 4 * A_PtrSize), "Ptr", pArr, "Int", A_Index - 1, "Ptr*", pEl) != 0 || !pEl)   ; GetElement
            continue
        ; Cached getters: ControlType 53, Name 55, IsOffscreen 70, BoundingRectangle 75
        ctrlType := 0
        DllCall(NumGet(NumGet(pEl + 0) + 53 * A_PtrSize), "Ptr", pEl, "Int*", ctrlType)
        role := UIA_RoleName(ctrlType)
        if (role != "") {
            off := 0
            DllCall(NumGet(NumGet(pEl + 0) + 70 * A_PtrSize), "Ptr", pEl, "Int*", off)
            if (!off) {
                DllCall("RtlZeroMemory", "Ptr", &rc, "UPtr", 16)
                hrRc := DllCall(NumGet(NumGet(pEl + 0) + 75 * A_PtrSize), "Ptr", pEl, "Ptr", &rc)
                x := NumGet(rc, 0, "Int"), y := NumGet(rc, 4, "Int")
                w := NumGet(rc, 8, "Int") - x, h := NumGet(rc, 12, "Int") - y
                if (hrRc = 0 && w >= 6 && h >= 6 && y >= 85) {
                    name := ""
                    pName := 0
                    if (DllCall(NumGet(NumGet(pEl + 0) + 55 * A_PtrSize), "Ptr", pEl, "Ptr*", pName) = 0 && pName) {
                        name := StrGet(pName, "UTF-16")
                        DllCall("oleaut32\SysFreeString", "Ptr", pName)
                    }
                    nameClean := Trim(RegExReplace(name, "[\r\n|]+", " "))
                    valClean := ""
                    cx := x + Round(w / 2)
                    cy := y + Round(h / 2)
                    if (role = "Edit" || role = "Combo" || role = "Doc") {
                        valRaw := UIA_GetCachedStringProp(pEl, 30045)
                        if (valRaw = "" && liveReads < 2 && (role = "Edit" || role = "Doc") && w >= 40 && h >= 20) {
                            UI_PumpTick()
                            valRaw := UIA_ReadPointText(cx, cy, 600)
                            liveReads++
                        }
                        valClean := Trim(RegExReplace(StrReplace(valRaw, Chr(0xFFFD), ""), "[\r\n|]+", " "))
                        if (StrLen(valClean) > 600)
                            valClean := SubStr(valClean, 1, 600) . "..."
                        if (StrLen(nameClean) > 200)
                            nameClean := SubStr(nameClean, 1, 200)
                    } else if (role = "Txt") {
                        if (StrLen(nameClean) > 240)
                            nameClean := SubStr(nameClean, 1, 240)
                    } else {
                        if (StrLen(nameClean) > 120)
                            nameClean := SubStr(nameClean, 1, 120)
                    }
                    displayLabel := nameClean
                    if (valClean != "") {
                        if (nameClean = "" || nameClean = valClean)
                            displayLabel := valClean
                        else
                            displayLabel := nameClean . " [val: " . valClean . "]"
                    }
                    if (displayLabel != "" || role = "Edit" || role = "Combo" || role = "Doc") {
                        id := nextId
                        nextId++
                        g_UIA_Map[id] := {x: x, y: y, w: w, h: h, cx: cx, cy: cy, role: role, name: nameClean, val: valClean}
                        lines.Push(id . "|" . role . "|" . displayLabel . "|" . cx . "," . cy)
                    }
                }
            }
        }
        ObjRelease(pEl)
    }
    ObjRelease(pArr)
    return (nextId > 1)
}

UIA_WalkNode(pEl, depth, maxDepth, ByRef lines, ByRef nextId, maxNodes) {
    global g_pWalker, g_UIA_Map
    if (!pEl || depth > maxDepth || nextId > maxNodes)
        return

    ; CurrentControlType (index 21), CurrentName (index 23), CurrentBoundingRectangle (index 43)
    ctrlType := 0
    DllCall(NumGet(NumGet(pEl + 0) + 21 * A_PtrSize), "Ptr", pEl, "Int*", ctrlType)
    role := UIA_RoleName(ctrlType)

    if (role != "") {
        name := ""
        pName := 0
        if (DllCall(NumGet(NumGet(pEl + 0) + 23 * A_PtrSize), "Ptr", pEl, "Ptr*", pName) = 0 && pName) {
            name := StrGet(pName, "UTF-16")
            DllCall("oleaut32\SysFreeString", "Ptr", pName)
        }
        ; RECT is 4 ints (16 bytes)
        VarSetCapacity(rc, 16, 0)
        hrRc := DllCall(NumGet(NumGet(pEl + 0) + 43 * A_PtrSize), "Ptr", pEl, "Ptr", &rc)
        x := NumGet(rc, 0, "Int"), y := NumGet(rc, 4, "Int")
        r := NumGet(rc, 8, "Int"), b := NumGet(rc, 12, "Int")
        w := r - x, h := b - y

        nameClean := Trim(RegExReplace(name, "[\r\n|]+", " "))
        valClean := ""
        if (hrRc = 0 && w >= 6 && h >= 6) {
            if (role = "Edit" || role = "Combo" || role = "Doc") {
                valRaw := UIA_ReadLiveText(pEl, 600)
                valClean := Trim(RegExReplace(StrReplace(valRaw, Chr(0xFFFD), ""), "[\r\n|]+", " "))
                if (StrLen(valClean) > 600)
                    valClean := SubStr(valClean, 1, 600) . "..."
                if (StrLen(nameClean) > 200)
                    nameClean := SubStr(nameClean, 1, 200)
            } else if (role = "Txt") {
                if (StrLen(nameClean) > 240)
                    nameClean := SubStr(nameClean, 1, 240)
            } else {
                if (StrLen(nameClean) > 120)
                    nameClean := SubStr(nameClean, 1, 120)
            }
            displayLabel := nameClean
            if (valClean != "") {
                if (nameClean = "" || nameClean = valClean)
                    displayLabel := valClean
                else
                    displayLabel := nameClean . " [val: " . valClean . "]"
            }
            if (displayLabel != "" || role = "Edit" || role = "Combo" || role = "Doc") {
                cx := x + Round(w / 2)
                cy := y + Round(h / 2)
                id := nextId
                nextId++
                g_UIA_Map[id] := {x: x, y: y, w: w, h: h, cx: cx, cy: cy, role: role, name: nameClean, val: valClean}
                lines.Push(id . "|" . role . "|" . displayLabel . "|" . cx . "," . cy)
            }
        }
    }

    ; Recurse via GetFirstChildElement (index 4) / GetNextSiblingElement (index 6)
    pChild := 0
    if (DllCall(NumGet(NumGet(g_pWalker + 0) + 4 * A_PtrSize), "Ptr", g_pWalker, "Ptr", pEl, "Ptr*", pChild) = 0 && pChild) {
        while (pChild && nextId <= maxNodes) {
            UIA_WalkNode(pChild, depth + 1, maxDepth, lines, nextId, maxNodes)
            pNext := 0
            DllCall(NumGet(NumGet(g_pWalker + 0) + 6 * A_PtrSize), "Ptr", g_pWalker, "Ptr", pChild, "Ptr*", pNext)
            ObjRelease(pChild)
            pChild := pNext
        }
        if (pChild)
            ObjRelease(pChild)
    }
}



; Read a cached VT_BSTR property (e.g. 30045 = UIA_ValueValuePropertyId) from an element
; fetched with AutomationElementMode_None. Zero extra cross-process calls.
UIA_GetCachedStringProp(pEl, propId) {
    if (!pEl)
        return ""
    VarSetCapacity(var, 24, 0)
    ; IUIAutomationElement::GetCachedPropertyValue (vtable index 12)
    hr := DllCall(NumGet(NumGet(pEl + 0) + 12 * A_PtrSize), "Ptr", pEl, "Int", propId, "Ptr", &var)
    out := ""
    if (hr = 0) {
        vt := NumGet(var, 0, "UShort")
        if (vt = 8) {   ; VT_BSTR
            pStr := NumGet(var, 8, "Ptr")
            if (pStr)
                out := StrGet(pStr, "UTF-16")
        }
        DllCall("oleaut32\VariantClear", "Ptr", &var)
    }
    return out
}

; Read ValuePattern (10002) or TextPattern (10014) from a live IUIAutomationElement.
UIA_ReadLiveText(pEl, maxLen := 600) {
    if (!pEl)
        return ""
    out := ""
    ; Try IUIAutomationValuePattern (PatternId = 10002)
    pUnk := 0
    if (DllCall(NumGet(NumGet(pEl + 0) + 16 * A_PtrSize), "Ptr", pEl, "Int", 10002, "Ptr*", pUnk) = 0 && pUnk) {
        pValPat := ComObjQuery(pUnk, "{a94cd8b1-0844-4cd6-9d2d-640537ab39e9}")
        ObjRelease(pUnk)
        if (pValPat) {
            pBstr := 0
            ; IUIAutomationValuePattern::get_CurrentValue (vtable index 4)
            if (DllCall(NumGet(NumGet(pValPat + 0) + 4 * A_PtrSize), "Ptr", pValPat, "Ptr*", pBstr) = 0 && pBstr) {
                out := StrGet(pBstr, "UTF-16")
                DllCall("oleaut32\SysFreeString", "Ptr", pBstr)
            }
            ObjRelease(pValPat)
        }
    }
    if (Trim(out) != "")
        return out
    ; Fallback: IUIAutomationTextPattern (PatternId = 10014) -> get_DocumentRange -> GetText
    pUnk := 0
    if (DllCall(NumGet(NumGet(pEl + 0) + 16 * A_PtrSize), "Ptr", pEl, "Int", 10014, "Ptr*", pUnk) = 0 && pUnk) {
        pTxtPat := ComObjQuery(pUnk, "{32eba289-3583-42c9-9c59-3b6d9a1e9b6a}")
        ObjRelease(pUnk)
        if (pTxtPat) {
            pRange := 0
            ; IUIAutomationTextPattern::get_DocumentRange (vtable index 7)
            if (DllCall(NumGet(NumGet(pTxtPat + 0) + 7 * A_PtrSize), "Ptr", pTxtPat, "Ptr*", pRange) = 0 && pRange) {
                pBstr := 0
                ; IUIAutomationTextRange::GetText (vtable index 12)
                if (DllCall(NumGet(NumGet(pRange + 0) + 12 * A_PtrSize), "Ptr", pRange, "Int", maxLen, "Ptr*", pBstr) = 0 && pBstr) {
                    out := StrGet(pBstr, "UTF-16")
                    DllCall("oleaut32\SysFreeString", "Ptr", pBstr)
                }
                ObjRelease(pRange)
            }
            ObjRelease(pTxtPat)
        }
    }
    return out
}

; Live lookup at (cx, cy) only for Edit/Doc controls whose cached Value was empty (e.g. TextPattern editors).
UIA_ReadPointText(cx, cy, maxLen := 600) {
    global g_pUIA
    if (!g_pUIA)
        return ""
    pt := (cx & 0xFFFFFFFF) | ((cy & 0xFFFFFFFF) << 32)
    pLive := 0
    ; IUIAutomation::ElementFromPoint (vtable index 7)
    if (DllCall(NumGet(NumGet(g_pUIA + 0) + 7 * A_PtrSize), "Ptr", g_pUIA, "Int64", pt, "Ptr*", pLive) != 0 || !pLive)
        return ""
    out := UIA_ReadLiveText(pLive, maxLen)
    ObjRelease(pLive)
    return out
}

; Return uncovered gap rectangle(s) {x, y, w, h} where UIA returned nothing (canvas, games, custom-drawn panes).
; Returns [] if UIA already covers >= 88% of the window, skipping OCR completely to save time.
OCR_FindUncoveredGaps(hwnd, uiMap) {
    gaps := []
    if (!hwnd || !WinExist("ahk_id " . hwnd))
        return gaps
    WinGetPos, sx, sy, sw, sh, ahk_id %hwnd%
    if (sw < 32 || sh < 32)
        return gaps
    if (!IsObject(uiMap) || uiMap.Count() = 0) {
        gaps.Push({x: sx, y: sy, w: sw, h: sh})
        return gaps
    }
    cols := 8, rows := 6
    cellW := sw / cols, cellH := sh / rows
    cov := {}
    Loop, %rows% {
        r := A_Index
        Loop, %cols%
            cov[r . "," . A_Index] := false
    }
    for id, el in uiMap {
        if (el.w < 12 || el.h < 12)
            continue
        if (el.name = "" && el.val = "" && el.role != "Edit" && el.role != "Combo" && el.role != "Doc")
            continue
        if ((el.role = "Edit" || el.role = "Doc") && el.val = "" && el.w * el.h > sw * sh * 0.20)
            continue
        ex1 := el.x - sx, ey1 := el.y - sy
        ex2 := ex1 + el.w, ey2 := ey1 + el.h
        c1 := Max(1, Floor(ex1 / cellW) + 1)
        c2 := Min(cols, Ceil(ex2 / cellW))
        r1 := Max(1, Floor(ey1 / cellH) + 1)
        r2 := Min(rows, Ceil(ey2 / cellH))
        r := r1
        while (r <= r2) {
            c := c1
            while (c <= c2) {
                cov[r . "," . c] := true
                c++
            }
            r++
        }
    }
    uncovCount := 0
    totalCells := cols * rows
    minR := 999, maxR := 0, minC := 999, maxC := 0
    Loop, %rows% {
        r := A_Index
        Loop, %cols% {
            c := A_Index
            if (!cov[r . "," . c]) {
                uncovCount++
                if (r < minR)
                    minR := r
                if (r > maxR)
                    maxR := r
                if (c < minC)
                    minC := c
                if (c > maxC)
                    maxC := c
            }
        }
    }
    ratio := uncovCount / totalCells
    if (ratio < 0.12)
        return gaps   ; UIA covers >= 88% of window: skip OCR completely
    if (ratio > 0.65) {
        gaps.Push({x: sx, y: sy, w: sw, h: sh})
        return gaps
    }
    gx := sx + Floor((minC - 1) * cellW)
    gy := sy + Floor((minR - 1) * cellH)
    gw := Min(sx + sw - gx, Ceil((maxC - minC + 1) * cellW))
    gh := Min(sy + sh - gy, Ceil((maxR - minR + 1) * cellH))
    if (gw >= 80 && gh >= 50)
        gaps.Push({x: gx, y: gy, w: gw, h: gh})
    return gaps
}

; Merge OCR lines ("text@x,y") against UIA elements by screen position and text overlap.
; Drops OCR lines that duplicate an existing UIA element to save tokens and keep exact UIA text.
Perception_MergeOcrWithUia(ocrData, uiMap) {
    if (ocrData = "")
        return ""
    if (!IsObject(uiMap) || uiMap.Count() = 0)
        return ocrData
    kept := ""
    Loop, Parse, ocrData, `n, `r
    {
        ln := Trim(A_LoopField)
        if (ln = "")
            continue
        if (!RegExMatch(ln, "^(.*)@(-?\d+),(-?\d+)$", m)) {
            kept .= (kept != "" ? "`n" : "") . ln
            continue
        }
        otxt := Trim(m1)
        ox := m2 + 0, oy := m3 + 0
        if (otxt = "")
            continue
        otxtLow := RegExReplace(Format("{:L}", otxt), "\s+", " ")
        isDup := false
        for id, el in uiMap {
            refTxt := Trim(el.name . " " . el.val)
            if (refTxt = "")
                continue
            pad := 8
            inside := (ox >= el.x - pad && ox <= el.x + el.w + pad && oy >= el.y - pad && oy <= el.y + el.h + pad)
            near := (Abs(ox - el.cx) <= 22 && Abs(oy - el.cy) <= 18)
            if (!inside && !near)
                continue
            refLow := RegExReplace(Format("{:L}", refTxt), "\s+", " ")
            if (refLow = otxtLow || InStr(refLow, otxtLow) || (StrLen(refLow) >= 4 && InStr(otxtLow, refLow))) {
                isDup := true
                break
            }
            if (inside && (el.role = "Edit" || el.role = "Doc") && StrLen(el.val) >= 12) {
                isDup := true
                break
            }
        }
        if (!isDup)
            kept .= (kept != "" ? "`n" : "") . ln
    }
    return kept
}

; Universal Windows 10/11 Native OCR with screen (x,y) region coordinates (zero installs!)
OCR_CaptureWindowRegions(hwnd, uiMap := "") {
    global hOrb, hToast, g_OrbX, g_OrbY, g_OrbSize, g_ToastTX, g_ToastTY, g_ToastW, g_ToastH
    if (!hwnd || !WinExist("ahk_id " . hwnd))
        return ""
    gaps := OCR_FindUncoveredGaps(hwnd, uiMap)
    if (gaps.Length() = 0)
        return ""

    allOcr := ""
    hdcScreen := DllCall("GetDC", "Ptr", 0, "Ptr")
    hdcMem    := DllCall("CreateCompatibleDC", "Ptr", hdcScreen, "Ptr")
    VarSetCapacity(clsidPng, 16, 0)
    DllCall("ole32\CLSIDFromString", "WStr", "{557CF400-1A04-11D3-9A73-0000F81EF32E}", "Ptr", &clsidPng)

    for idx, g in gaps {
        sx := g.x, sy := g.y, sw := g.w, sh := g.h
        if (sw < 32 || sh < 32)
            continue
        tmpPng := A_Temp . "\skydive_ocr.png"
        FileDelete, %tmpPng%

        ; Only hide Orb/Toast if they actually overlap this gap, and restore IMMEDIATELY after BitBlt
        hidOrb := (hOrb && g_OrbX < sx + sw && g_OrbX + g_OrbSize > sx && g_OrbY < sy + sh && g_OrbY + g_OrbSize > sy)
        hidToast := (hToast && g_ToastW > 0 && g_ToastTX < sx + sw && g_ToastTX + g_ToastW > sx && g_ToastTY < sy + sh && g_ToastTY + g_ToastH > sy && DllCall("IsWindowVisible", "Ptr", hToast))

        hbm := DllCall("CreateCompatibleBitmap", "Ptr", hdcScreen, "Int", sw, "Int", sh, "Ptr")
        obm := DllCall("SelectObject", "Ptr", hdcMem, "Ptr", hbm, "Ptr")
        DllCall("BitBlt", "Ptr", hdcMem, "Int", 0, "Int", 0, "Int", sw, "Int", sh
              , "Ptr", hdcScreen, "Int", sx, "Int", sy, "UInt", 0x00CC0020)

        ; Restore immediately after BitBlt — NEVER keep Orb hidden during scaling/PNG save/OCR wait

        pBmp := 0
        DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hbm, "Ptr", 0, "Ptr*", pBmp)
        ; Balanced upscaling capped at 2200px wide with fast bilinear interpolation (no hitching)
        ocrScale := (sw <= 1000) ? 1.5 : ((sw <= 1600) ? 1.25 : 1.0)
        if (sw * ocrScale > 2200)
            ocrScale := 2200.0 / sw
        if (pBmp) {
            saveBmp := pBmp
            pScaled := 0, pSG := 0
            if (ocrScale > 1.05) {
                nw := Round(sw * ocrScale), nh := Round(sh * ocrScale)
                DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", nw, "Int", nh, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", pScaled)
                DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pScaled, "Ptr*", pSG)
                DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", pSG, "Int", 5)
                DllCall("gdiplus\GdipDrawImageRectRect", "Ptr", pSG, "Ptr", pBmp
                      , "Float", 0, "Float", 0, "Float", nw, "Float", nh
                      , "Float", 0, "Float", 0, "Float", sw, "Float", sh, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
                saveBmp := pScaled
            }
            DllCall("gdiplus\GdipSaveImageToFile", "Ptr", saveBmp, "WStr", tmpPng, "Ptr", &clsidPng, "Ptr", 0)
            if (pSG)
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pSG)
            if (pScaled)
                DllCall("gdiplus\GdipDisposeImage", "Ptr", pScaled)
            DllCall("gdiplus\GdipDisposeImage", "Ptr", pBmp)
        }
        DllCall("SelectObject", "Ptr", hdcMem, "Ptr", obm)
        DllCall("DeleteObject", "Ptr", hbm)

        if (FileExist(tmpPng)) {
            UI_PumpTick()
            part := OCR_Fast(tmpPng, sx, sy, ocrScale)
            if (part != "")
                allOcr .= (allOcr != "" ? "`n" : "") . part
        }
    }

    DllCall("DeleteDC", "Ptr", hdcMem)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdcScreen)
    return Trim(allOcr)
}

; ---- Persistent OCR worker (PowerShell + WinRT loaded once) ----
OCR_EnsureServer() {
    global OCR_PID
    ; Reuse our own running worker if it is alive.
    if (OCR_PID) {
        Process, Exist, %OCR_PID%
        if (ErrorLevel)
            return
    }
    ; No live worker: kill an orphan from a previous script instance (recorded in a pid file,
    ; so no WMI query blocks the UI thread), then start a fresh one.
    pidFile := A_Temp . "\skydive_ocrsrv.pid"
    if (FileExist(pidFile)) {
        FileReadLine, oldPid, %pidFile%, 1
        if (oldPid != "")
            Process, Close, %oldPid%
        FileDelete, %pidFile%
    }
    req := A_Temp . "\skydive_ocr.req"
    txt := A_Temp . "\skydive_ocr.txt"
    done := A_Temp . "\skydive_ocr.done"
    FileDelete, %req%
    FileDelete, %done%
    ps =
(
Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type -AssemblyName System.Drawing
$asTask=([System.WindowsRuntimeSystemExtensions].GetMethods()|?{$_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation``1'})[0]
function Aw($o,$t){$m=$asTask.MakeGenericMethod($t);$k=$m.Invoke($null,@($o));$k.Wait(-1)|Out-Null;$k.Result}
function ExtractLines($res,$sx,$sy,$sc){
 $arr=@()
 if(!$res){return $arr}
 foreach($ln in $res.Lines){
  if($ln.Words.Count -gt 0){
   $x1=1e9;$y1=1e9;$x2=0;$y2=0
   foreach($w in $ln.Words){$rc=$w.BoundingRect;if($rc.X -lt $x1){$x1=$rc.X};if($rc.Y -lt $y1){$y1=$rc.Y};if(($rc.X+$rc.Width) -gt $x2){$x2=$rc.X+$rc.Width};if(($rc.Y+$rc.Height) -gt $y2){$y2=$rc.Y+$rc.Height}}
   $x=[int]((($x1+$x2)/2/$sc)+$sx);$y=[int]((($y1+$y2)/2/$sc)+$sy)
   $t=($ln.Text -replace '[\r\n|]+',' ').Trim()
   if($t.Length -ge 2){$arr+=[pscustomobject]@{T=$t;X=$x;Y=$y}}
  }
 }
 return $arr
}
[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]|Out-Null
[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics.Imaging,ContentType=WindowsRuntime]|Out-Null
[Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]|Out-Null
$e1=[Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
$req='__REQ__';$txt='__TXT__';$done='__DONE__'
while($true){
 if(Test-Path $req){
  $out=@()
  $tmpInv=''
  try{
   $p=(Get-Content $req -Raw).Trim().Split('|');Remove-Item $req -Force
   $imgPath=$p[0];$sx=[double]$p[1];$sy=[double]$p[2];$sc=[double]$p[3]
   $usePath=$imgPath
   try{
    $bmp=[System.Drawing.Bitmap]::FromFile($imgPath)
    $bw=$bmp.Width;$bh=$bmp.Height
    $stX=[Math]::Max(1,[int]($bw/24));$stY=[Math]::Max(1,[int]($bh/18))
    $lumSum=0.0;$lumCnt=0
    for($yy=0;$yy -lt $bh;$yy+=$stY){for($xx=0;$xx -lt $bw;$xx+=$stX){$px=$bmp.GetPixel($xx,$yy);$lumSum+=(0.299*$px.R+0.587*$px.G+0.114*$px.B);$lumCnt++}}
    $avgLum=if($lumCnt -gt 0){$lumSum/$lumCnt}else{255}
    if($avgLum -lt 110){
     $inv=New-Object System.Drawing.Bitmap($bw,$bh)
     $gr=[System.Drawing.Graphics]::FromImage($inv)
     $cm=New-Object System.Drawing.Imaging.ColorMatrix
     $cm.Matrix00=-1.25;$cm.Matrix11=-1.25;$cm.Matrix22=-1.25;$cm.Matrix33=1.0;$cm.Matrix44=1.0
     $cm.Matrix40=1.12;$cm.Matrix41=1.12;$cm.Matrix42=1.12
     $ia=New-Object System.Drawing.Imaging.ImageAttributes
     $ia.SetColorMatrix($cm)
     $gr.DrawImage($bmp,(New-Object System.Drawing.Rectangle(0,0,$bw,$bh)),0,0,$bw,$bh,[System.Drawing.GraphicsUnit]::Pixel,$ia)
     $gr.Dispose();$ia.Dispose()
     $tmpInv=$imgPath+'.inv.png'
     $inv.Save($tmpInv,[System.Drawing.Imaging.ImageFormat]::Png)
     $inv.Dispose()
     $usePath=$tmpInv
    }
    $bmp.Dispose()
   }catch{}
   $f=Aw ([Windows.Storage.StorageFile]::GetFileFromPathAsync($usePath)) ([Windows.Storage.StorageFile])
   $s=Aw ($f.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
   $d=Aw ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($s)) ([Windows.Graphics.Imaging.BitmapDecoder])
   $b0=Aw ($d.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
   $b=[Windows.Graphics.Imaging.SoftwareBitmap]::Convert($b0,[Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8)
   if($e1){
    $r1=Aw ($e1.RecognizeAsync($b)) ([Windows.Media.Ocr.OcrResult])
    foreach($it in (ExtractLines $r1 $sx $sy $sc)){$out+=($it.T+'@'+$it.X+','+$it.Y)}
   }
   try{$b.Dispose();$b0.Dispose();$s.Dispose()}catch{}
   if($tmpInv -and (Test-Path $tmpInv)){try{Remove-Item $tmpInv -Force}catch{}}
  }catch{$out+=('OCR_ERR: '+$_.Exception.Message)}
  [IO.File]::WriteAllLines($txt,[string[]]$out,[Text.Encoding]::UTF8)
  New-Item $done -ItemType File -Force|Out-Null
 } else {Start-Sleep -Milliseconds 8}
}
)
    ps := StrReplace(StrReplace(StrReplace(ps, "__REQ__", req), "__TXT__", txt), "__DONE__", done)
    srv := A_Temp . "\skydive_ocrsrv.ps1"
    FileDelete, %srv%
    FileAppend, %ps%, %srv%, UTF-8
    OCR_PID := Proc_RunHidden("powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ . srv . """")
    FileDelete, %pidFile%
    FileAppend, %OCR_PID%, %pidFile%
}

; Run the WinRT OCR once in a fresh PowerShell and return "text@x,y" lines.
OCR_RunOneShot(bmp, sx, sy, scale) {
    outFile := A_Temp . "\skydive_ocr_out.txt"
    FileDelete, %outFile%
    psFile := A_Temp . "\skydive_ocr_once.ps1"
    FileDelete, %psFile%
    ps := "Add-Type -AssemblyName System.Runtime.WindowsRuntime`r`n"
        . "`$asTask=([System.WindowsRuntimeSystemExtensions].GetMethods()|?{`$_.Name -eq 'AsTask' -and `$_.GetParameters().Count -eq 1 -and `$_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation``1'})[0]`r`n"
        . "function Aw(`$o,`$t){`$m=`$asTask.MakeGenericMethod(`$t);`$k=`$m.Invoke(`$null,@(`$o));`$k.Wait(-1)|Out-Null;`$k.Result}`r`n"
        . "[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]|Out-Null`r`n"
        . "[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics.Imaging,ContentType=WindowsRuntime]|Out-Null`r`n"
        . "[Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]|Out-Null`r`n"
        . "`$e=[Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()`r`n"
        . "`$f=Aw ([Windows.Storage.StorageFile]::GetFileFromPathAsync('" . bmp . "')) ([Windows.Storage.StorageFile])`r`n"
        . "`$s=Aw (`$f.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])`r`n"
        . "`$d=Aw ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync(`$s)) ([Windows.Graphics.Imaging.BitmapDecoder])`r`n"
        . "`$b=Aw (`$d.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])`r`n"
        . "`$r=Aw (`$e.RecognizeAsync(`$b)) ([Windows.Media.Ocr.OcrResult])`r`n"
        . "`$out=@()`r`n"
        . "foreach(`$ln in `$r.Lines){if(`$ln.Words.Count -gt 0){`$x1=(`$ln.Words|Measure-Object -Property {`$_.BoundingRect.X} -Minimum).Minimum;`$y1=(`$ln.Words|Measure-Object -Property {`$_.BoundingRect.Y} -Minimum).Minimum;`$x2=(`$ln.Words|Measure-Object -Property {`$_.BoundingRect.X+`$_.BoundingRect.Width} -Maximum).Maximum;`$y2=(`$ln.Words|Measure-Object -Property {`$_.BoundingRect.Y+`$_.BoundingRect.Height} -Maximum).Maximum;`$x=[int](((`$x1+`$x2)/2/" . scale . ")+" . sx . ");`$y=[int](((`$y1+`$y2)/2/" . scale . ")+" . sy . ");`$t=(`$ln.Text -replace '[\r\n|]+',' ').Trim();if(`$t.Length -ge 2){`$out+=(`$t+'@'+`$x+','+`$y)}}}`r`n"
        . "[IO.File]::WriteAllLines('" . outFile . "', [string[]]`$out, [Text.Encoding]::UTF8)`r`n"
    FileAppend, %ps%, %psFile%, UTF-8
    ocrTmpPid := Proc_RunHidden("powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ . psFile . """")
    Loop, 300 {
        if FileExist(outFile)
            break
        UI_PumpTick()
        Sleep, 20
        if (Mod(A_Index, 10) = 0)
            Process, Exist, %ocrTmpPid%
        if (!ErrorLevel && FileExist(outFile))
            break
    }
    out := ""
    if (FileExist(outFile)) {
        FileRead, out, *P65001 %outFile%
        FileDelete, %outFile%
    }
    FileDelete, %psFile%
    FileDelete, %bmp%
    return Trim(out)
}
OCR_Fast(png, sx, sy, scale) {
    OCR_EnsureServer()
    req := A_Temp . "\skydive_ocr.req"
    txt := A_Temp . "\skydive_ocr.txt"
    done := A_Temp . "\skydive_ocr.done"
    FileDelete, %done%
    FileDelete, %txt%
    tmpReq := req . ".tmp"
    FileDelete, %tmpReq%
    FileAppend, % png . "|" . sx . "|" . sy . "|" . scale, %tmpReq%, UTF-8-RAW
    FileMove, %tmpReq%, %req%, 1
    Loop, 290 {
        if (FileExist(done))
            break
        if (Mod(A_Index, 3) = 0)
            UI_PumpTick()
        Sleep, 12
    }
    out := ""
    if (FileExist(txt)) {
        FileRead, out, *P65001 %txt%
        FileDelete, %txt%
    }
    FileDelete, %done%
    FileDelete, %png%
    return Trim(out)
}

; Non-blocking: return the OCR text if the worker has finished, else "".
OCR_CollectResult() {
    done := A_Temp . "\skydive_ocr.done"
    txt := A_Temp . "\skydive_ocr.txt"
    out := ""
    if (FileExist(done)) {
        if (FileExist(txt)) {
            FileRead, out, *P65001 %txt%
            FileDelete, %txt%
        }
        FileDelete, %done%
    }
    return Trim(out)
}
UIA_RoleName(ctrlType) {
    static roles := {50000: "Btn", 50002: "Chk", 50003: "Combo", 50004: "Edit"
                   , 50005: "Link", 50007: "Item", 50011: "Menu", 50013: "Radio"
                   , 50019: "Tab", 50020: "Txt", 50030: "Doc"}
    return roles.HasKey(ctrlType) ? roles[ctrlType] : ""
}

; ============================================================================
; 3. FALLBACK PERCEPTION: GDI+ CROPPED JPEG (Q50) + SET-OF-MARK + BASE64
; ============================================================================

Vision_CaptureTargetJpegB64(hwnd, cropArr := "") {
    UI_SyncPillCapture()
    global g_UIA_Map, g_Abort, g_VisStatic, g_SetLive, g_SetFrames, g_SetFps, g_SetCapPx
    n := g_SetLive ? g_SetFrames : 1
    if (IsObject(cropArr) && cropArr.Length() = 4) {
        sx := cropArr[1], sy := cropArr[2], sw := cropArr[3], sh := cropArr[4]
    } else if (hwnd && WinExist("ahk_id " . hwnd)) {
        WinGetPos, sx, sy, sw, sh, ahk_id %hwnd%
    } else {
        sx := 0, sy := 0, sw := A_ScreenWidth, sh := A_ScreenHeight
    }
    if (sw < 16 || sh < 16)
        return ""

    ; semi-live stream: 5 frames, one every 500 ms; the last one is CURRENT
    frames := []
    nextAt := A_TickCount
    Loop, %n% {
        while (A_TickCount < nextAt && !g_Abort) {
            Sleep, 15
            UI_PumpTick()
        }
        if (g_Abort)
            break
        nextAt += 1000 // g_SetFps
        frames.Push({hbm: Vision_GrabFrame(sx, sy, sw, sh), t: A_TickCount})
    }
    if (g_Abort) {
        for i, f in frames
            DllCall("DeleteObject", "Ptr", f.hbm)
        return ""
    }

    ; no motion = all frames pixel-identical
    g_VisStatic := true
    size := sw * sh * 4
    VarSetCapacity(cur, size, 0), VarSetCapacity(old, size, 0)
    DllCall("GetBitmapBits", "Ptr", frames[n].hbm, "Int", size, "Ptr", &cur)
    Loop, % n - 1 {
        DllCall("GetBitmapBits", "Ptr", frames[A_Index].hbm, "Int", size, "Ptr", &old)
        if (DllCall("msvcrt\memcmp", "Ptr", &cur, "Ptr", &old, "UPtr", size, "Cdecl Int")) {
            g_VisStatic := false
            break
        }
    }

    ; layout: CURRENT on top (full width), 4 older frames in a 2x2 grid below
    maxW := g_SetCapPx
    scale := (sw > maxW) ? (maxW / sw) : 1.0
    dw := Round(sw * scale)
    dh := Round(sh * scale)
    hw := dw // 2, hh := dh // 2
    TS := 1.12   ; newest (5/5 CURRENT) frame drawn slightly larger via world transform
    TW := Round(dw * TS), TH := Round(dh * TS), ox := (TW - dw) // 2
    global g_VisSX, g_VisSY, g_VisSW, g_VisSH, g_VisDW, g_VisDH
    g_VisSX := sx, g_VisSY := sy, g_VisSW := sw, g_VisSH := sh, g_VisDW := dw, g_VisDH := dh

    pDstBmp := 0
    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", TW, "Int", TH + (g_VisStatic ? 0 : hh * (n // 2)), "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", pDstBmp)
    pG := 0
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pDstBmp, "Ptr*", pG)
    DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", pG, "Int", 7) ; HighQualityBicubic
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", pG, "Int", 4)
    Loop, % g_VisStatic ? 0 : n - 1
        Vision_DrawFrame(pG, frames[A_Index].hbm, ox + Mod(A_Index - 1, 2) * hw, TH + ((A_Index - 1) // 2) * hh, hw, hh, sw, sh)
    ; newest frame + its overlays are drawn in logical (dw x dh) coords, scaled up by TS
    DllCall("gdiplus\GdipScaleWorldTransform", "Ptr", pG, "Float", TS, "Float", TS, "Int", 0)
    Vision_DrawFrame(pG, frames[n].hbm, 0, 0, dw, dh, sw, sh)

    ; Real-coordinate grid: image stays compressed, but labels are REAL screen coords (click X Y can use them directly)
    pGridPen := Gdip_CreatePen(0x66FFEB3B, 1)
    pLblBg := Gdip_BrushCreateSolid(0xB0000000)
    pFine := Gdip_CreatePen(0x30FFEB3B, 1)
    gx := (sx // 50 + 1) * 50
    while (gx < sx + sw) {
        bx := (gx - sx) * scale
        DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pFine, "Float", bx, "Float", 0, "Float", bx, "Float", dh)
        gx += 50
    }
    gy := (sy // 50 + 1) * 50
    while (gy < sy + sh) {
        by := (gy - sy) * scale
        DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pFine, "Float", 0, "Float", by, "Float", dw, "Float", by)
        gy += 50
    }
    Gdip_DeletePen(pFine)
    gx := (sx // 100 + 1) * 100
    while (gx < sx + sw) {
        bx := (gx - sx) * scale
        DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pGridPen, "Float", bx, "Float", 0, "Float", bx, "Float", dh)
        Gdip_FillRoundedRectangle(pG, pLblBg, bx + 1, 0, 26, 11, 2)
        Gdip_DrawText(pG, gx, bx + 2, 0, 26, 11, "Arial", 7.5, 0xFFFFEB3B, true, false)
        gx += 100
    }
    gy := (sy // 100 + 1) * 100
    while (gy < sy + sh) {
        by := (gy - sy) * scale
        DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pGridPen, "Float", 0, "Float", by, "Float", dw, "Float", by)
        Gdip_FillRoundedRectangle(pG, pLblBg, 0, by + 1, 26, 11, 2)
        Gdip_DrawText(pG, gy, 1, by + 1, 26, 11, "Arial", 7.5, 0xFFFFEB3B, true, false)
        gy += 100
    }
    gx := (sx // 200 + 1) * 200
    while (gx < sx + sw) {
        gy := (sy // 200 + 1) * 200
        while (gy < sy + sh) {
            bx := (gx - sx) * scale
            by := (gy - sy) * scale
            if (bx < dw - 44 && by < dh - 12) {
                Gdip_FillRoundedRectangle(pG, pLblBg, bx + 2, by + 2, 42, 11, 2)
                Gdip_DrawText(pG, gx . "," . gy, bx + 3, by + 2, 42, 11, "Arial", 7.5, 0xFFFFEB3B, true, false)
            }
            gy += 200
        }
        gx += 200
    }
    Gdip_DeleteBrush(pLblBg)
    Gdip_DeletePen(pGridPen)

    ; Draw Set-of-Mark numbered badges over known UIA coordinates
    pTagBg := Gdip_BrushCreateSolid(0xDD0EA5E9)
    for id, el in g_UIA_Map {
        if (id > 40)
            break
        bx := (el.x - sx) * scale
        by := (el.y - sy) * scale
        if (bx >= 0 && by >= 0 && bx < dw - 18 && by < dh - 14) {
            Gdip_FillRoundedRectangle(pG, pTagBg, bx, by, 20, 13, 3)
            Gdip_DrawText(pG, id, bx + 1, by, 18, 13, "Arial", 7.5, 0xFFFFFFFF, true, true)
        }
    }
    Gdip_DeleteBrush(pTagBg)

    Vision_Stamp(pG, n . "/" . n . " CURRENT", dw, dh, 0xEEDC2626)
    DllCall("gdiplus\GdipResetWorldTransform", "Ptr", pG)
    ; order stamps + separators (device coords from here on)
    pSep := Gdip_CreatePen(0xFF000000, 4)
    DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pSep, "Float", 0, "Float", TH, "Float", TW, "Float", TH)
    DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pSep, "Float", 0, "Float", TH + hh, "Float", TW, "Float", TH + hh)
    DllCall("gdiplus\GdipDrawLine", "Ptr", pG, "Ptr", pSep, "Float", hw + ox, "Float", TH, "Float", hw + ox, "Float", TH + hh * (n // 2))
    Gdip_DeletePen(pSep)
    Loop, % g_VisStatic ? 0 : n - 1
        Vision_Stamp(pG, A_Index . "/" . n . (A_Index = 1 ? " OLDEST" : " OLD") . "  -" . Round((frames[n].t - frames[A_Index].t) / 1000, 1) . "s"
            , ox + Mod(A_Index - 1, 2) * hw + hw, TH + ((A_Index - 1) // 2) * hh + hh, 0xDD000000)

    b64 := Gdip_BitmapToJpegBase64(pDstBmp, 50)
    Vision_SaveDebugJpeg(b64)   ; skydive_last_vision.jpg = exactly what the AI gets

    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pG)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", pDstBmp)
    for i, f in frames
        DllCall("DeleteObject", "Ptr", f.hbm)
    return b64
}

Vision_GrabFrame(sx, sy, sw, sh) {
    global hOrb, hToast
    ; hide Orb/Toast only for the BitBlt itself
    hidVisToast := (hToast && DllCall("IsWindowVisible", "Ptr", hToast))
    hdcScreen := DllCall("GetDC", "Ptr", 0, "Ptr")
    hdcMem := DllCall("CreateCompatibleDC", "Ptr", hdcScreen, "Ptr")
    hbm := DllCall("CreateCompatibleBitmap", "Ptr", hdcScreen, "Int", sw, "Int", sh, "Ptr")
    obm := DllCall("SelectObject", "Ptr", hdcMem, "Ptr", hbm, "Ptr")
    DllCall("BitBlt", "Ptr", hdcMem, "Int", 0, "Int", 0, "Int", sw, "Int", sh, "Ptr", hdcScreen, "Int", sx, "Int", sy, "UInt", 0x00CC0020)
    DllCall("SelectObject", "Ptr", hdcMem, "Ptr", obm)
    DllCall("DeleteDC", "Ptr", hdcMem)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdcScreen)
    return hbm
}

Vision_DrawFrame(pG, hbm, x, y, w, h, sw, sh) {
    pSrc := 0
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hbm, "Ptr", 0, "Ptr*", pSrc)
    DllCall("gdiplus\GdipDrawImageRectRect", "Ptr", pG, "Ptr", pSrc
          , "Float", x, "Float", y, "Float", w, "Float", h
          , "Float", 0, "Float", 0, "Float", sw, "Float", sh, "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", pSrc)
}

Vision_Stamp(pG, text, right, bottom, argb) {
    br := Gdip_BrushCreateSolid(argb)
    Gdip_FillRoundedRectangle(pG, br, right - 128, bottom - 22, 124, 18, 4)
    Gdip_DeleteBrush(br)
    Gdip_DrawText(pG, text, right - 128, bottom - 22, 124, 18, "Arial", 9, 0xFFFFFFFF, true, true)
}


; ============================================================================
; 4. INVISIBLE EDGE WEBVIEW (GOOGLE AI MODE VIA CDP / NATIVE WINHTTP WS)
; ============================================================================

WebView_WarmUp:
    OCR_EnsureServer()   ; PowerShell OCR worker boots alongside Edge
    UIA_Init()
    if (g_WebViewMode || API_KEY = "")
        g_SessionReady := WebView_StartSession()
    g_Loading := false
    g_LoadedTick := A_TickCount
    if (g_CmdOpen) {
        Cmd_Refocus()   ; the browser may have taken focus while it opened
        Chat_Redraw()
    }
return

; read the target window in the background, only when its pixels changed
Screen_Prefetch:
    Critical   ; never overlap an agent capture
    if (g_Loading || g_Running || !g_CmdOpen || A_TickCount - g_KeyTick < 2500 || !g_TargetHwnd || !WinExist("ahk_id " . g_TargetHwnd))
        return
    if (g_Buf = "" || g_PrefetchKey = g_KeyTick)   ; nothing typed, or already scanned this pause
        return
    g_PrefetchKey := g_KeyTick
    sig := Screen_Sig(g_TargetHwnd)
    if (IsObject(g_ScrCache) && g_ScrCache.sig = sig) {
        g_ScrCache.tick := A_TickCount   ; unchanged: still valid
        return
    }
    keepMap := g_UIA_Map
    tree := UIA_ReadRaw(g_TargetHwnd)
    if (tree.count) {
        tree.ocr := OCR_CaptureWindowRegions(g_TargetHwnd, tree.map)
        tree.sig := sig, tree.tick := A_TickCount
        g_ScrCache := tree
    }
    g_UIA_Map := keepMap
return

Screen_Sig(hwnd) {
    WinGetPos, x, y, w, h, ahk_id %hwnd%
    sw := 160, sh := 90
    scr := DllCall("GetDC", "Ptr", 0, "Ptr")
    mem := DllCall("CreateCompatibleDC", "Ptr", scr, "Ptr")
    VarSetCapacity(bi, 40, 0), NumPut(40, bi, 0, "UInt"), NumPut(sw, bi, 4, "Int"), NumPut(-sh, bi, 8, "Int"), NumPut(1, bi, 12, "UShort"), NumPut(32, bi, 14, "UShort")
    bits := 0
    bm := DllCall("CreateDIBSection", "Ptr", scr, "Ptr", &bi, "UInt", 0, "Ptr*", bits, "Ptr", 0, "UInt", 0, "Ptr")
    old := DllCall("SelectObject", "Ptr", mem, "Ptr", bm, "Ptr")
    DllCall("SetStretchBltMode", "Ptr", mem, "Int", 4)
    DllCall("StretchBlt", "Ptr", mem, "Int", 0, "Int", 0, "Int", sw, "Int", sh, "Ptr", scr, "Int", x, "Int", y, "Int", w, "Int", h, "UInt", 0x00CC0020)
    DllCall("GdiFlush")
    crc := DllCall("ntdll\RtlComputeCrc32", "UInt", 0, "Ptr", bits, "UInt", sw * sh * 4, "UInt")
    DllCall("SelectObject", "Ptr", mem, "Ptr", old), DllCall("DeleteObject", "Ptr", bm)
    DllCall("DeleteDC", "Ptr", mem), DllCall("ReleaseDC", "Ptr", 0, "Ptr", scr)
    return hwnd . "|" . x . "," . y . "," . w . "," . h . "|" . crc
}

; prefetched read, only if the window still looks exactly the same
Screen_Cached(hwnd) {
    global g_ScrCache
    if (IsObject(g_ScrCache) && A_TickCount - g_ScrCache.tick < 5000 && g_ScrCache.sig = Screen_Sig(hwnd))
        return g_ScrCache
    return ""
}

; One fresh chat per app launch; reused for every prompt afterwards.
WebView_StartSession() {
    global AI_URL, g_RulesSent, g_MsgSinceRules, g_PrevUITree, g_LastScreenSig, g_LastVisSig, g_LastOcrSent
    g_RulesSent := false   ; new/reloaded chat has no rules yet
    g_PrevUITree := "", g_LastScreenSig := "", g_LastVisSig := "", g_LastOcrSent := ""   ; new chat has no earlier screen
    g_MsgSinceRules := 0
    existed := (WebView_GetDebugTargetUrl() != "")
    wsUrl := WebView_EnsureRunning()
    if (wsUrl = "")
        return false
    if (existed)
        CDP_SendRaw(wsUrl, "{""id"":1,""method"":""Page.navigate"",""params"":{""url"":" . Jxon_Dump(AI_URL) . "}}", 5000)
    if (!WebView_WaitReady())
        return false
    wsLive := WebView_GetDebugTargetUrl()
    WebView_ClearComposer(wsLive)   ; drop stale drafts such as an old "hi"
    WebView_IsLoggedIn(wsLive)
    return true
}

; FAST_MODE: appended to the rules when sent. Shorter replies, whole tasks in one chain, no extra reads.
FastRules(t) {
    global g_PsVisible
    if (t = "")
        return t
    if (g_PsVisible)
        t .= "`nVISIBLE POWERSHELL (overrides FAST MODE): always end a ps chain with RS and read the window before DONE:.`n"
    return t . "`nFAST MODE (OVERRIDE): Put the entire task in ONE DO: chain and end with DONE: <3-6 words> after it runs. NEVER append RS or RSV for keys, holds, clicks, games, music, typing, or opening apps. Only use RS when the prompt explicitly asks to read/copy/verify text. No preamble, no explanations. Show the final answer as CARD: auto | <text> (or CARD: x,y | <text> with real screen pixels); unboxed text is not allowed. Point at things with CALLOUT: x1,y1,x2,y2 | <label>.`n"
}

; Webview has no image, so visual work (drawing, painting) ends right after the chain with DONE, no RS.
WebView_FixRules(t) {
    t := StrReplace(t, "MUST end with one RS (or RS for visual results).", "MUST end with one RS ONLY when text or UI state must be read back; for hold, key presses, games, music/piano, or animations, omit RS and reply DONE: <3-7 words> after the DO chain runs. Never write DONE: without a DO chain that actually ran.")
    t := StrReplace(t, "Anything about looks or visual presence (including 'do you see') needs RS before you answer.", "You cannot see images in this mode. For questions about looks, say you cannot see them; use RS only for text on screen.")
    if (InStr(t, "VERIFY:"))
        t .= "`nDRAWING (OVERRIDE): you cannot see the result, so never use RS or scroll/zoom for drawing or painting. Put open plus every drag in ONE chain, then DONE: on the next line of the SAME reply. open already waits for the new window. Example: draw a box in paint -> DO: open mspaint || drag 650,300 950,300 || drag 950,300 950,550 || drag 950,550 650,550 || drag 650,550 650,300`nDONE: Box drawn in MS Paint.`n"
    return t
}

; Opens a new chat, then waits for the empty input box.
WebView_NewChat(wsUrl) {
    global g_RulesSent, g_MsgSinceRules
    global AI_URL
    ; load the home page (always a new chat): the "New chat" button is missing when the sidebar is collapsed
    CDP_SendRaw(wsUrl, "{""id"":1,""method"":""Page.navigate"",""params"":{""url"":" . Jxon_Dump(AI_URL) . "}}", 5000)
    g_RulesSent := false, g_MsgSinceRules := 0   ; the new chat has no rules yet
    Sleep, 1500   ; let the old page unload first
    if (!WebView_WaitReady())
        return false
    WebView_ClearComposer(WebView_GetDebugTargetUrl())
    return true
}

; Empties ChatGPT's input box.
WebView_ClearComposer(wsUrl) {
    if (wsUrl = "")
        return
    js := "(function(){var el=document.querySelector('#prompt-textarea, div[contenteditable=""true""], textarea');if(!el)return 'NO';el.focus();var r=document.createRange();r.selectNodeContents(el);var s=getSelection();s.removeAllRanges();s.addRange(r);if(el.tagName==='TEXTAREA'){el.value='';el.dispatchEvent(new Event('input',{bubbles:true}));}else{document.execCommand('delete',false,null);}return 'OK';})()"
    CDP_EvalJS(wsUrl, js, 3000)
}

WebView_IsLoggedIn(wsUrl := "") {
    global g_WebLoggedIn
    if (wsUrl = "")
        wsUrl := WebView_GetDebugTargetUrl()
    if (wsUrl = "")
        return false
    js := "(function(){if(document.querySelector('[data-testid=""accounts-profile-button""],[data-testid=""user-menu""],nav img[alt]'))return '1';var bs=document.querySelectorAll('button,a');for(var i=0;i<bs.length;i++){var t=(bs[i].innerText||'').trim();if(/^(Log in|Sign up|Sign in)$/i.test(t)&&bs[i].offsetParent!==null)return '0';}return document.querySelector('nav')?'1':'0';})()"
    res := Trim(CDP_EvalJS(wsUrl, js, 2500))
    g_WebLoggedIn := (res = "1")
    return g_WebLoggedIn
}

WebView_WaitReady() {
    wsUrl := WebView_EnsureRunning()
    Loop, 40 {
        Loop, 8 {
            UI_PumpTick()
            Sleep, 33
        }
        fresh := WebView_GetDebugTargetUrl()
        if (fresh != "")
            wsUrl := fresh
        ready := CDP_EvalJS(wsUrl, "(function(){var el=document.querySelector('#prompt-textarea, div[contenteditable=""true""], textarea');return (el && el.offsetParent!==null)?'OK':'';})()", 2500)
        if (ready = "OK") {
            Sleep, 200
            return true
        }
    }
    return false
}

WebView_FindEdge() {
    candidates := [ "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
                  , "C:\Program Files\Microsoft\Edge\Application\msedge.exe"
                  , "C:\Program Files\Google\Chrome\Application\chrome.exe"
                  , "C:\Program Files (x86)\Google\Chrome\Application\chrome.exe" ]
    for i, path in candidates {
        if FileExist(path)
            return path
    }
    return ""
}

WebView_GetDebugTargetUrl() {
    global CDP_PORT
    try {
        req := ComObjCreate("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(1000, 1000, 1500, 1500)
        req.Open("GET", "http://127.0.0.1:" . CDP_PORT . "/json/list", true)
        req.Send()
        t0 := A_TickCount
        while (!req.WaitForResponse(0)) {
            if (A_TickCount - t0 > 2000)
                return ""
            Sleep, 10
        }
        if (req.Status != 200)
            return ""
        list := Jxon_Load(req.ResponseText)
        if (!IsObject(list))
            return ""
        for i, item in list {
            if (item.type = "page" && InStr(item.url, "chatgpt.com"))
                return item.webSocketDebuggerUrl
        }
        for i, item in list {
            if (item.type = "page" && item.webSocketDebuggerUrl != "")
                return item.webSocketDebuggerUrl
        }
    } catch {
        return ""
    }
    return ""
}

WebView_EnsureRunning() {
    global AI_URL, CDP_PORT, EDGE_PROFILE_DIR, EDGE_PID, EDGE_HWND, EDGE_VISIBLE, g_CmdOpen, hCmd
    wsUrl := WebView_GetDebugTargetUrl()
    if (wsUrl != "")
        return wsUrl

    edgeExe := WebView_FindEdge()
    if (edgeExe = "") {
        UI_ShowToast("Can't find Edge or Chrome", 4500, "confirm")
        return ""
    }
    FileCreateDir, %EDGE_PROFILE_DIR%
    cmd := """" . edgeExe . """ --app=" . AI_URL
        . " --remote-debugging-port=" . CDP_PORT
        . " --user-data-dir=""" . EDGE_PROFILE_DIR . """"
        . " --window-position=-32000,-32000 --window-size=1100,820"
        . " --no-first-run --no-default-browser-check --disable-gpu-sandbox"
        . " --disable-background-timer-throttling --disable-renderer-backgrounding --disable-backgrounding-occluded-windows --disable-features=CalculateNativeWinOcclusion,IntensiveWakeUpThrottling,TabHoverCardImages --disable-ipc-flooding-protection --disable-hang-monitor"
    Run, %cmd%,, Hide, EDGE_PID
    Process, Priority, %EDGE_PID%, BelowNormal

    Loop, 24 {
        Loop, 10 {
            UI_PumpTick()
            Sleep, 30
        }
        if (g_CmdOpen && !WinActive("ahk_id " . hCmd)) {
            WinActivate, ahk_id %hCmd%
            GuiControl, Cmd:Focus, CmdInput
        }
        wsUrl := WebView_GetDebugTargetUrl()
        if (wsUrl != "") {
            hwnd := WebView_FindBrowserHwnd()
            if (hwnd) {
                EDGE_HWND := hwnd
                if (!EDGE_VISIBLE)
                    WebView_Stash()
            }
            return wsUrl
        }
    }
    return ""
}

; Keep the window "shown" (so Chrome keeps rendering) but offscreen and off the taskbar.
WebView_Stash() {
    global EDGE_HWND, g_TargetHwnd
    if (!EDGE_HWND)
        return
    ; On-screen (never occluded/offscreen), fully see-through, click-through, behind everything
    global g_CmdOpen, hCmd
    WinSet, ExStyle, +0x80, ahk_id %EDGE_HWND%
    WinSet, ExStyle, +0x20, ahk_id %EDGE_HWND%
    WinSet, Transparent, 1, ahk_id %EDGE_HWND%
    DllCall("ShowWindow", "Ptr", EDGE_HWND, "Int", 4)   ; SW_SHOWNOACTIVATE: show without taking focus
    DllCall("SetWindowPos", "Ptr", EDGE_HWND, "Ptr", 1, "Int", 0, "Int", 0, "Int", 1100, "Int", 820, "UInt", 0x10)   ; HWND_BOTTOM, SWP_NOACTIVATE
    ; Give focus straight back to whatever the user was in
    if (g_CmdOpen && WinExist("ahk_id " . hCmd)) {
        WinActivate, ahk_id %hCmd%
        GuiControl, Cmd:Focus, CmdInput
    } else if (g_TargetHwnd && WinExist("ahk_id " . g_TargetHwnd))
        WinActivate, ahk_id %g_TargetHwnd%
}

WebView_FindBrowserHwnd() {
    global EDGE_PID, CDP_PORT, EDGE_PROFILE_DIR
    ; 1. Fast path: match EDGE_PID directly if it owns a Chrome_WidgetWin_1 window
    if (EDGE_PID) {
        WinGet, h, ID, ahk_pid %EDGE_PID% ahk_class Chrome_WidgetWin_1
        if (h)
            return h
    }
    ; 2. Match any Edge/Chrome process launched with our CDP port or SkydiveAHK profile
    targetPids := {}
    try {
        wmi := ComObjGet("winmgmts:")
        q := "SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name='msedge.exe' OR Name='chrome.exe'"
        for proc in wmi.ExecQuery(q) {
            cl := proc.CommandLine
            if (InStr(cl, "remote-debugging-port=" . CDP_PORT) || InStr(cl, "SkydiveAHK"))
                targetPids[proc.ProcessId] := true
        }
    }
    DetectHiddenWindows, On
    WinGet, wList, List, ahk_class Chrome_WidgetWin_1
    Loop, %wList% {
        hw := wList%A_Index%
        WinGet, wPid, PID, ahk_id %hw%
        WinGetTitle, wTitle, ahk_id %hw%
        if (targetPids.HasKey(wPid) && wTitle != "")
            return hw
    }
    Loop, %wList% {
        hw := wList%A_Index%
        WinGet, wPid, PID, ahk_id %hw%
        if (targetPids.HasKey(wPid))
            return hw
    }
    return 0
}

WebView_ToggleVisible() {
    global EDGE_PID, EDGE_HWND, EDGE_VISIBLE
    if (!EDGE_HWND || !WinExist("ahk_id " . EDGE_HWND))
        EDGE_HWND := WebView_FindBrowserHwnd()

    if (!EDGE_HWND) {
        UI_ShowToast("Starting ChatGPT browser...", 0, "thinking")
        WebView_EnsureRunning()
        Loop, 12 {
            Sleep, 250
            EDGE_HWND := WebView_FindBrowserHwnd()
            if (EDGE_HWND)
                break
        }
    }

    if (!EDGE_HWND) {
        UI_ShowToast("ChatGPT browser window not found", 3500, "confirm")
        return
    }

    if (EDGE_VISIBLE) {
        WebView_Stash()
        EDGE_VISIBLE := false
        UI_ShowToast("ChatGPT browser hidden", 2000, "idle")
    } else {
        wx := Round((A_ScreenWidth - 1020) / 2)
        wy := Round((A_ScreenHeight - 740) / 2)
        WinSet, ExStyle, -0x80, ahk_id %EDGE_HWND%
        WinSet, ExStyle, -0x20, ahk_id %EDGE_HWND%
        WinSet, Transparent, Off, ahk_id %EDGE_HWND%
        WinShow, ahk_id %EDGE_HWND%
        WinRestore, ahk_id %EDGE_HWND%
        WinMove, ahk_id %EDGE_HWND%,, %wx%, %wy%, 1020, 740
        WinActivate, ahk_id %EDGE_HWND%
        EDGE_VISIBLE := true
        UI_ShowToast("ChatGPT browser visible (Ctrl+Alt+B to hide)", 2800, "idle")
    }
}

; Send JS expression over native Windows WinHTTP WebSocket (CDP Runtime.evaluate)
; ---- Persistent CDP websocket (opened once, reused; reopened on failure) ----
CDP_Close() {
    global g_hWs, g_hConn, g_hSess, g_WsUrl
    if (g_hWs) {
        DllCall("winhttp\WinHttpWebSocketClose", "Ptr", g_hWs, "UShort", 1000, "Ptr", 0, "UInt", 0)
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", g_hWs)
    }
    if (g_hConn)
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", g_hConn)
    if (g_hSess)
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", g_hSess)
    g_hWs := 0, g_hConn := 0, g_hSess := 0, g_WsUrl := ""
}

CDP_Open(wsUrl, timeoutMs) {
    global g_hWs, g_hConn, g_hSess, g_WsUrl
    CDP_Close()
    if (!RegExMatch(wsUrl, "ws://([^:/]+):(\d+)(/.*)", m))
        return false
    host := m1, port := m2 + 0, path := m3
    hS := DllCall("winhttp\WinHttpOpen", "WStr", "SkydiveAHK/1.0", "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
    if (!hS)
        return false
    DllCall("winhttp\WinHttpSetTimeouts", "Ptr", hS, "Int", timeoutMs, "Int", timeoutMs, "Int", timeoutMs, "Int", timeoutMs)
    hC := DllCall("winhttp\WinHttpConnect", "Ptr", hS, "WStr", host, "UShort", port, "UInt", 0, "Ptr")
    if (!hC) {
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hS)
        return false
    }
    hR := DllCall("winhttp\WinHttpOpenRequest", "Ptr", hC, "WStr", "GET", "WStr", path, "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
    DllCall("winhttp\WinHttpSetOption", "Ptr", hR, "UInt", 114, "Ptr", 0, "UInt", 0)
    ok := DllCall("winhttp\WinHttpSendRequest", "Ptr", hR, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt", 0, "UInt", 0, "Ptr", 0)
    if (ok)
        ok := DllCall("winhttp\WinHttpReceiveResponse", "Ptr", hR, "Ptr", 0)
    hW := 0
    if (ok)
        hW := DllCall("winhttp\WinHttpWebSocketCompleteUpgrade", "Ptr", hR, "Ptr", 0, "Ptr")
    DllCall("winhttp\WinHttpCloseHandle", "Ptr", hR)
    if (!hW) {
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hC)
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hS)
        return false
    }
    g_hWs := hW, g_hConn := hC, g_hSess := hS, g_WsUrl := wsUrl
    ; Make the page believe it is focused/active, even when stashed
    for i, cmd in ["{""id"":9001,""method"":""Emulation.setFocusEmulationEnabled"",""params"":{""enabled"":true}}"
                 , "{""id"":9002,""method"":""Page.setWebLifecycleState"",""params"":{""state"":""active""}}"
                 , "{""id"":9003,""method"":""Emulation.setCPUThrottlingRate"",""params"":{""rate"":1}}"] {
        bl := StrPut(cmd, "UTF-8") - 1
        VarSetCapacity(b0, bl, 0)
        StrPut(cmd, &b0, bl, "UTF-8")
        DllCall("winhttp\WinHttpWebSocketSend", "Ptr", hW, "Int", 2, "Ptr", &b0, "UInt", bl)
    }
    return true
}

; Critical: a timer or hotkey must not use the shared socket between a send and its reply.
CDP_EvalJS(wsUrl, jsExpr, timeoutMs := 6000) {
    wasCritical := A_IsCritical
    Critical
    result := CDP_EvalJS_Locked(wsUrl, jsExpr, timeoutMs)
    Critical, %wasCritical%
    return result
}

CDP_EvalJS_Locked(wsUrl, jsExpr, timeoutMs := 6000) {
    global g_hWs, g_WsUrl, g_CdpId
    Loop, 2 {
        if (!g_hWs || g_WsUrl != wsUrl) {
            if (!CDP_Open(wsUrl, 8000))
                return ""
        }
        g_CdpId++
        id := g_CdpId
        payload := "{""id"":" . id . ",""method"":""Runtime.evaluate"",""params"":{""expression"":"
                 . Jxon_Dump(jsExpr) . ",""returnByValue"":true,""awaitPromise"":false}}"
        byteLen := StrPut(payload, "UTF-8") - 1
        VarSetCapacity(buf, byteLen, 0)
        StrPut(payload, &buf, byteLen, "UTF-8")
        if (DllCall("winhttp\WinHttpWebSocketSend", "Ptr", g_hWs, "Int", 2, "Ptr", &buf, "UInt", byteLen) != 0) {
            CDP_Close()
            continue
        }
        failed := false
        Loop, 6 {
            cap := 4194304
            VarSetCapacity(acc, cap, 0)
            total := 0
            Loop {
                rd := 0, bt := 0
                err := DllCall("winhttp\WinHttpWebSocketReceive", "Ptr", g_hWs, "Ptr", &acc + total, "UInt", cap - total, "UInt*", rd, "Int*", bt)
                if (err != 0 || bt = 4) {
                    failed := true
                    break
                }
                total += rd
                if (bt = 2 || bt = 0)
                    break
                if (total >= cap) {
                    failed := true
                    break
                }
            }
            if (failed)
                break
            raw := StrGet(&acc, total, "UTF-8")
            try {
                parsed := Jxon_Load(raw)
            } catch {
                continue
            }
            if (IsObject(parsed) && parsed.id = id) {
                if (IsObject(parsed.result) && IsObject(parsed.result.result))
                    return parsed.result.result.value
                return ""
            }
        }
        CDP_Close()
    }
    return ""
}

CDP_EvalJS_Old(wsUrl, jsExpr, timeoutMs := 6000) {
    if (!RegExMatch(wsUrl, "ws://([^:/]+):(\d+)(/.*)", m))
        return ""
    host := m1, port := m2 + 0, path := m3

    hSession := DllCall("winhttp\WinHttpOpen", "WStr", "SkydiveAHK/1.0", "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
    if (!hSession)
        return ""
    DllCall("winhttp\WinHttpSetTimeouts", "Ptr", hSession, "Int", timeoutMs, "Int", timeoutMs, "Int", timeoutMs, "Int", timeoutMs)
    hConnect := DllCall("winhttp\WinHttpConnect", "Ptr", hSession, "WStr", host, "UShort", port, "UInt", 0, "Ptr")
    if (!hConnect) {
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
        return ""
    }
    hReq := DllCall("winhttp\WinHttpOpenRequest", "Ptr", hConnect, "WStr", "GET", "WStr", path, "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
    ; WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET = 114
    DllCall("winhttp\WinHttpSetOption", "Ptr", hReq, "UInt", 114, "Ptr", 0, "UInt", 0)
    ok := DllCall("winhttp\WinHttpSendRequest", "Ptr", hReq, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt", 0, "UInt", 0, "Ptr", 0)
    if (ok)
        ok := DllCall("winhttp\WinHttpReceiveResponse", "Ptr", hReq, "Ptr", 0)
    hWs := 0
    if (ok)
        hWs := DllCall("winhttp\WinHttpWebSocketCompleteUpgrade", "Ptr", hReq, "Ptr", 0, "Ptr")
    DllCall("winhttp\WinHttpCloseHandle", "Ptr", hReq)

    resultText := ""
    if (hWs) {
        payload := "{""id"":1,""method"":""Runtime.evaluate"",""params"":{""expression"":"
                 . Jxon_Dump(jsExpr) . ",""returnByValue"":true,""awaitPromise"":false}}"
        byteLen := StrPut(payload, "UTF-8") - 1
        VarSetCapacity(buf, byteLen, 0)
        StrPut(payload, &buf, byteLen, "UTF-8")
        ; WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE = 2
        DllCall("winhttp\WinHttpWebSocketSend", "Ptr", hWs, "Int", 2, "Ptr", &buf, "UInt", byteLen)

        ; Receive fragments until complete UTF-8 message
        rawResp := ""
        VarSetCapacity(recvBuf, 65536, 0)
        Loop, 40 {
            bytesRead := 0, bufType := 0
            err := DllCall("winhttp\WinHttpWebSocketReceive", "Ptr", hWs, "Ptr", &recvBuf, "UInt", 65536, "UInt*", bytesRead, "Int*", bufType)
            if (err != 0 || bytesRead = 0)
                break
            rawResp .= StrGet(&recvBuf, bytesRead, "UTF-8")
            ; 2 = UTF8_MESSAGE (complete), 3 = UTF8_FRAGMENT (more coming)
            if (bufType = 2 || bufType = 4)
                break
        }
        DllCall("winhttp\WinHttpWebSocketClose", "Ptr", hWs, "UShort", 1000, "Ptr", 0, "UInt", 0)
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hWs)

        try {
            parsed := Jxon_Load(rawResp)
            if (IsObject(parsed) && IsObject(parsed.result) && IsObject(parsed.result.result))
                resultText := parsed.result.result.value
        }
    }
    DllCall("winhttp\WinHttpCloseHandle", "Ptr", hConnect)
    DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
    return resultText
}

CDP_SendRaw(wsUrl, jsonPayload, timeoutMs := 5000) {
    if (!RegExMatch(wsUrl, "ws://([^:/]+):(\d+)(/.*)", m))
        return ""
    host := m1, port := m2 + 0, path := m3
    hSession := DllCall("winhttp\WinHttpOpen", "WStr", "SkydiveAHK/1.0", "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
    if (!hSession)
        return ""
    DllCall("winhttp\WinHttpSetTimeouts", "Ptr", hSession, "Int", timeoutMs, "Int", timeoutMs, "Int", timeoutMs, "Int", timeoutMs)
    hConnect := DllCall("winhttp\WinHttpConnect", "Ptr", hSession, "WStr", host, "UShort", port, "UInt", 0, "Ptr")
    if (!hConnect) {
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
        return ""
    }
    hReq := DllCall("winhttp\WinHttpOpenRequest", "Ptr", hConnect, "WStr", "GET", "WStr", path, "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
    DllCall("winhttp\WinHttpSetOption", "Ptr", hReq, "UInt", 114, "Ptr", 0, "UInt", 0)
    ok := DllCall("winhttp\WinHttpSendRequest", "Ptr", hReq, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt", 0, "UInt", 0, "Ptr", 0)
    if (ok)
        ok := DllCall("winhttp\WinHttpReceiveResponse", "Ptr", hReq, "Ptr", 0)
    hWs := 0
    if (ok)
        hWs := DllCall("winhttp\WinHttpWebSocketCompleteUpgrade", "Ptr", hReq, "Ptr", 0, "Ptr")
    DllCall("winhttp\WinHttpCloseHandle", "Ptr", hReq)
    resp := ""
    if (hWs) {
        byteLen := StrPut(jsonPayload, "UTF-8") - 1
        VarSetCapacity(buf, byteLen, 0)
        StrPut(jsonPayload, &buf, byteLen, "UTF-8")
        DllCall("winhttp\WinHttpWebSocketSend", "Ptr", hWs, "Int", 2, "Ptr", &buf, "UInt", byteLen)
        VarSetCapacity(recvBuf, 32768, 0)
        bytesRead := 0, bufType := 0
        DllCall("winhttp\WinHttpWebSocketReceive", "Ptr", hWs, "Ptr", &recvBuf, "UInt", 32768, "UInt*", bytesRead, "Int*", bufType)
        if (bytesRead > 0)
            resp := StrGet(&recvBuf, bytesRead, "UTF-8")
        DllCall("winhttp\WinHttpWebSocketClose", "Ptr", hWs, "UShort", 1000, "Ptr", 0, "UInt", 0)
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hWs)
    }
    DllCall("winhttp\WinHttpCloseHandle", "Ptr", hConnect)
    DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
    return resp
}

UriEncode(str) {
    len := StrPut(str, "UTF-8") - 1
    VarSetCapacity(buf, len, 0)
    StrPut(str, &buf, len, "UTF-8")
    out := ""
    Loop, %len% {
        b := NumGet(buf, A_Index - 1, "UChar")
        if ((b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
            || b = 0x2D || b = 0x5F || b = 0x2E || b = 0x7E)
            out .= Chr(b)
        else
            out .= "%" . Format("{:02X}", b)
    }
    return out
}

WebView_ResetSession() {
    ; Does NOT start a new chat; only waits for the input box.
    return WebView_WaitReady()
}

; JS: finds ChatGPT replies. Its markup differs between accounts and changes over time, so try several.
; __skR() = reply nodes, __skK(list) = identity of the newest one.
WebView_RepliesJS() {
    js := "window.__skR=function(){var s=['[data-assistant-markdown]','[data-message-role=assistant]','[data-response-body]','[data-message-author-role=assistant]','[data-turn=assistant]','.agent-turn','main .markdown'];for(var i=0;i<s.length;i++){var n=document.querySelectorAll(s[i]);if(n.length)return n;}return [];};"
        . "window.__skK=function(p){if(!p.length)return '';var e=p[p.length-1],t=e.closest('[data-testid^=conversation-turn]');return e.getAttribute('data-response-body')||e.getAttribute('data-message-id')||(t&&t.getAttribute('data-testid'))||('n'+p.length);};"
    return js
}

; Logs the tags around the newest DO: text on the page, to find the right reply selector.
WebView_DumpReply(wsUrl) {
    js := "(function(){var a=document.querySelectorAll('main *, body *'),e=null;for(var i=0;i<a.length;i++){if((a[i].textContent||'').trim().indexOf('DO:')===0)e=a[i];}if(!e){var m=document.querySelector('main')||document.body,d={};m.querySelectorAll('*').forEach(function(x){for(var k=0;k<x.attributes.length;k++){var q=x.attributes[k];if(q.name.indexOf('data-')===0)d[q.name+(/role|testid|turn/.test(q.name)?'='+q.value.slice(0,30):'')]=1;}});return 'no DO: on '+location.href+' | visible='+document.visibilityState+' size='+innerWidth+'x'+innerHeight+' iframes='+document.querySelectorAll('iframe').length+' | attrs: '+Object.keys(d).slice(0,60).join(', ')+' | text end: '+(m.innerText||'').slice(-500).replace(/\s+/g,' ');}var o=[];while(e&&e.tagName!=='BODY'){var at=[];for(var j=0;j<e.attributes.length;j++)at.push(e.attributes[j].name+'='+e.attributes[j].value.slice(0,40));o.push(e.tagName+' '+at.join(' '));e=e.parentElement;}return o.join(' < ');})()"
    DebugLog("Reply DOM: " . CDP_EvalJS(wsUrl, js, 4000))
}

; Ask ChatGPT Web (https://chatgpt.com) via invisible Edge WebView (multi-selector, zero leaks)
WebView_GetAssistantJS() {
    js := "(function(){" . WebView_RepliesJS()
        . "function ser(n){if(n.nodeType===3)return n.nodeValue;if(n.nodeType!==1)return '';var g=n.tagName;if(stop||(n.classList&&n.classList.contains('sr-only'))||n.getAttribute('role')==='status')return '';if(g==='BUTTON'&&/^(Read aloud|More actions)/.test(n.getAttribute('aria-label')||'')){stop=true;return '';}if(g==='BUTTON'||g==='STYLE'||g==='SCRIPT'||g==='svg')return '';if(g==='PRE'){var c=n.querySelector('code');return '\n``````\n'+((c||n).textContent||'').replace(/\n$/,'')+'\n``````\n';}if(n.classList&&n.classList.contains('cm-content')){var ls=n.querySelectorAll('.cm-line'),o=[];for(var i=0;i<ls.length;i++)o.push(ls[i].textContent);return '\n``````\n'+o.join('\n')+'\n``````\n';}if(g==='BR')return '\n';var s='';for(var k=n.firstChild;k;k=k.nextSibling)s+=ser(k);if(/^(P|DIV|LI|H[1-6]|UL|OL|TR|BLOCKQUOTE|SECTION|TABLE)$/.test(g))s='\n'+s+'\n';return s;}"
        . "function fixCode(root,t){var bl=root.querySelectorAll('pre, .cm-content');for(var i=0;i<bl.length;i++){var b=bl[i];"
        . "if(b.parentElement&&b.parentElement.closest('pre, .cm-content'))continue;"
        . "var it=(b.innerText||'').replace(/\r\n/g,'\n').trim();if(!it)continue;var raw;"
        . "if(b.classList&&b.classList.contains('cm-content')){var ls=b.querySelectorAll('.cm-line'),o=[];for(var k=0;k<ls.length;k++)o.push(ls[k].textContent);raw=o.join('\n');}"
        . "else{var c=b.querySelector('code');raw=((c||b).textContent||'').replace(/\n$/,'');}"
        . "var pos=t.indexOf(it);if(pos>=0)t=t.slice(0,pos)+'\n``````\n'+raw+'\n``````\n'+t.slice(pos+it.length);}return t;}"
        . "function pickText(n){return n?n.a:'';}"
        . "var stop=false;function getNodes(){stop=false;"
        . "  var all=window.__skR();if(!all.length)return [];"
        . "  var e=all[all.length-1];if(window.__skK(all)===window.__skPrev)return [];"
        . "  var t=ser(e).replace(/\r\n/g,'\n').replace(/\n{3,}/g,'\n\n').trim();"
        . "  return t?[{a:t}]:[];"
        . "}"
    return js
}

; Appends one line to api_debug.log next to the script (never logs the API key).
DebugLog(msg) {
    global g_SetDebug
    if (!g_SetDebug)
        return
    FileAppend, % A_Hour ":" A_Min ":" A_Sec "." A_MSec " " msg "`n", %A_ScriptDir%\api_debug.log, UTF-8
}

; gpt-oss sometimes answers with a function call instead of text, and the API rejects it as tool_use_failed.
; The attempted call is inside "failed_generation". Turn it back into a normal "DO: ..." line.
Api_RecoverToolCall(errText) {
    if (!InStr(errText, "tool_use_failed"))
        return ""
    if (!RegExMatch(errText, """failed_generation""\s*:\s*""((?:\\.|[^""])*)""", fgm))
        return ""
    fgObj := ""
    try {
        fgJson := Jxon_Load("""" . fgm1 . """")
        fgObj := Jxon_Load(fgJson)
    } catch {
        return ""
    }
    if (!IsObject(fgObj))
        return ""
    fname := fgObj.name
    args := fgObj.arguments
    if (!IsObject(args) && args != "") {          ; arguments sometimes arrive as a JSON string
        try {
            args := Jxon_Load(args)
        } catch {
            args := ""
        }
    }
    cmdVal := ""
    if (IsObject(args)) {
        cmdVal := args.cmd != "" ? args.cmd : (args.DO != "" ? args.DO : (args.command != "" ? args.command : args.input))
        if (cmdVal = "") {                        ; unknown argument name: take the first value(s)
            for k, v in args {
                if (!IsObject(v))
                    cmdVal .= (cmdVal != "" ? " " : "") . v
            }
        }
    }
    if (cmdVal = "")
        return ""
    cmdVal := RegExReplace(cmdVal, "i)^\s*DO:\s*", "")
    ; the function name was the command itself (click, type, ps ...): put it back in front
    if (fname != "" && RegExMatch(fname, "i)^(click|dclick|rclick|mclick|xy|dxy|rxy|type|key|open|sleep|focus|scroll|hscroll|ps|getclip|drag|hover|hold|look)$")
        && !RegExMatch(cmdVal, "i)^" . fname . "(\s|$)"))
        cmdVal := fname . " " . cmdVal
    return "DO: " . StrReplace(StrReplace(cmdVal, "`r`n", "\n"), "`n", "\n")
}

; Chat API over one reused WinHTTP connection (async, non-streaming).
Api_ReadUtf8Body(req) {
    try {
        rb := req.ResponseBody
        pArr := ComObjValue(rb)
        if (!pArr)
            return req.ResponseText
        pData := 0
        if (DllCall("oleaut32\SafeArrayAccessData", "Ptr", pArr, "Ptr*", pData) = 0 && pData) {
            lBound := 0, uBound := -1
            DllCall("oleaut32\SafeArrayGetLBound", "Ptr", pArr, "UInt", 1, "Int*", lBound)
            DllCall("oleaut32\SafeArrayGetUBound", "Ptr", pArr, "UInt", 1, "Int*", uBound)
            cnt := uBound - lBound + 1
            out := (cnt > 0) ? StrGet(pData, cnt, "UTF-8") : ""
            DllCall("oleaut32\SafeArrayUnaccessData", "Ptr", pArr)
            return out
        }
    } catch {
    }
    try return req.ResponseText
    return ""
}

Api_AskAI(systemRules, userPrompt, imgB64 := "") {
    global API_KEY, API_MODEL, API_VISION_MODEL, g_ChatHistory, g_Abort
    global g_ModelScreenBlock, g_ScreenThisTurn, g_PrevUITree, g_LastScreenSig, g_LastVisSig, g_LastOcrSent
    global g_SetReasoningEffort
    k := 0
    msgs := []
    if (InStr(API_MODEL, "gpt-oss") && imgB64 = "")
        systemRules .= (systemRules != "" ? "`n" : "") . "You have no tools or functions. Never emit a function call or tool call: DO: and DONE: are plain text lines, not functions."
    if (systemRules != "") {
        sm := {}
        sm["role"] := "system"
        sm["content"] := systemRules
        k++
        msgs[k] := sm
    }
    if (imgB64 = "") {
        for i, h in g_ChatHistory {
            k++
            msgs[k] := h
        }
    }
    um := {}
    um["role"] := "user"
    if (imgB64 != "") {
        cArr := []
        p1 := {}, p1["type"] := "text", p1["text"] := userPrompt
        p2 := {}, p2["type"] := "image_url", p2["image_url"] := {"url": "data:image/jpeg;base64," . imgB64}
        cArr[1] := p1, cArr[2] := p2
        um["content"] := cArr
    } else {
        um["content"] := userPrompt
    }
    k++
    msgs[k] := um

    useModel := API_MODEL
    body := "{""model"":" . Jxon_Dump(useModel) . ",""messages"":" . Jxon_Dump(msgs)
        . ",""temperature"":0.2,""max_completion_tokens"":4000,""reasoning_effort"":" . Jxon_Dump(g_SetReasoningEffort) . ",""stream"":false}"
    bodyLen := StrPut(body, "UTF-8") - 1
    static http := ""   ; reused between requests so the TLS connection stays open

    attempt := 0, toolTries := 0
    ok := false, status := 0, fullReply := "", recoveredErr := false, rawResp := ""
    Loop {
        attempt++
        ok := false, status := 0, fullReply := "", recoveredErr := false, errText := "", rawResp := "", netErr := false
        t0 := A_TickCount
        try {
            if (!IsObject(http))
                http := ComObjCreate("WinHttp.WinHttpRequest.5.1")
            http.Open("POST", API_BASE_URL . "/chat/completions", true)   ; async: UI keeps animating
            http.SetTimeouts(10000, 10000, 30000, 150000)
            http.SetRequestHeader("Authorization", "Bearer " . API_KEY)
            http.SetRequestHeader("Content-Type", "application/json; charset=utf-8")
            DebugLog("POST bytes=" . bodyLen)
            http.Send(body)
            done := false
            while (!g_Abort && A_TickCount - t0 < 155000) {
                if (done := http.WaitForResponse(0))
                    break
                UI_PumpTick()
                Sleep, 10
            }
            if (done) {
                status := http.Status + 0
                rawResp := Api_ReadUtf8Body(http)
                ok := true
            } else
                http.Abort()
        } catch e {
            DebugLog("request failed: " . e.Message)
            netErr := true
            http := ""
        }
        if (ok && status = 200) {
            try {
                oj := Jxon_Load(rawResp)
                piece := oj.choices[1].message.content
                if (!IsObject(piece))
                    fullReply := piece
            }
        }
        DebugLog("HTTP status=" . status . " ms=" . (A_TickCount - t0))

        if (ok && status != 200) {
            errText := rawResp
            DebugLog("error body: " . SubStr(errText, 1, 1000))
            rec := Api_RecoverToolCall(errText)
            if (rec != "") {
                fullReply := rec
                status := 200
                recoveredErr := true
            }
        }

        isToolFail := (status = 400 && !recoveredErr && InStr(errText, "tool_use_failed"))
        isDailyCap := (status = 429 && InStr(errText, "free-models-per-day"))   ; daily free quota: retrying is pointless
        if (isToolFail)
            toolTries++
        retryDelay := 1
        if (status = 429 && RegExMatch(errText, "i)Please try again in ([0-9]+(?:\.[0-9]+)?)s", delayMatch))
            retryDelay := Ceil(delayMatch1) + 1
        if (!recoveredErr && !g_Abort && !isDailyCap && ((netErr && attempt = 1) || (attempt <= 3 && (status = 429 || status = 498 || status = 502 || status = 503)) || (isToolFail && toolTries <= 3))) {
            DebugLog("retry #" . attempt . " (status " . status . ")")
            waitUntil := A_TickCount + ((isToolFail || netErr) ? 200 : retryDelay * 1000)
            while (A_TickCount < waitUntil && !g_Abort) {
                Sleep, 16
                UI_PumpTick()
            }
            if (g_Abort)
                break
            continue
        }
        break
    }

    if (ok && status = 200 && !recoveredErr) {
        if (fullReply = "") {
            rec2 := Api_RecoverToolCall(rawResp)
            if (rec2 != "")
                fullReply := rec2
        }
        vis := Stream_Visible(fullReply)
        if (vis != "")
            UI_StreamUpdate(vis, false)
    }
    DebugLog("reply len=" . StrLen(fullReply) . " abort=" . g_Abort . " text=" . SubStr(fullReply, 1, 300))
    if (g_Abort) {
        Stream_Finish("")
        return ""
    }
    if ((!ok || status != 200) && imgB64 != "" && !g_Abort && !isDailyCap) {
        ; screenshot request failed (provider outage on image input): retry as text-only, tell the model
        DebugLog("vision request failed (status " . status . "): falling back to text-only")
        return Api_AskAI(systemRules, userPrompt . "`nScreenshot unavailable (provider error): decide from Screen elements and OCR only, do not claim you saw an image.", "")
    }
    if (!ok || status != 200) {
        if (isDailyCap)
            UI_ShowToast("Free daily limit reached (resets 00:00 UTC). Add credits to raise it.", 8000, "confirm")
        else
            UI_ShowToast("API error: " . (status ? status : "no response"), 5000, "confirm")
        Stream_Finish("")
        return ""
    }
    if (fullReply = "") {
        Stream_Finish("")
        return ""
    }
    Stream_Finish(fullReply)

    ; rolling history: last 8 messages (4 exchanges)
    newHist := []
    c := 0
    for i, h in g_ChatHistory {
        c++
        newHist[c] := h
    }
    ua := {}
    ua["role"] := "user"
    ; history keeps the prompt and command output but not the old screen listing (each request carries a fresh one)
    rxScreen := "s)Screen (elements|CHANGED|UNCHANGED).*?(?=\nCommand results:|\nUser Prompt:|$)"
    if (g_ScreenThisTurn) {
        for i, h in newHist
            if (h["role"] = "user")
                h["content"] := RegExReplace(h["content"], rxScreen, "")
    }
    ua["content"] := RegExReplace(userPrompt, rxScreen, g_ScreenThisTurn ? g_ModelScreenBlock : "")
    aa := {}
    aa["role"] := "assistant"
    aa["content"] := fullReply
    c++
    newHist[c] := ua
    c++
    newHist[c] := aa
    global g_GoalMsg
    if (!IsObject(g_GoalMsg))
        g_GoalMsg := ua

    g_ChatHistory := []
    g_ChatHistory[1] := g_GoalMsg
    start := (c > 6) ? c - 5 : 1
    j := 1
    Loop % c - start + 1 {
        idx := start + A_Index - 1
        if (newHist[idx] = g_GoalMsg)
            continue
        j++
        g_ChatHistory[j] := newHist[idx]
    }
    holder := false
    for i, h in g_ChatHistory
        if (InStr(h["content"], "Screen elements (input boxes listed first):"))
            holder := true
    if (!holder) {
        g_PrevUITree := ""
        g_LastScreenSig := ""
        g_LastVisSig := ""
        g_LastOcrSent := ""
    }
    return fullReply
}

; ---- screenshot helpers for the WebView path ----

; Puts a base64 JPEG on the Windows clipboard as a bitmap (what Ctrl+C on an image does).
Clip_SetImageFromB64(b64) {
    chars := StrLen(b64)
    size := 0
    DllCall("crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", chars, "UInt", 1, "Ptr", 0, "UInt*", size, "Ptr", 0, "Ptr", 0)
    if (!size)
        return false
    VarSetCapacity(bin, size, 0)
    DllCall("crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", chars, "UInt", 1, "Ptr", &bin, "UInt*", size, "Ptr", 0, "Ptr", 0)
    pStream := DllCall("shlwapi\SHCreateMemStream", "Ptr", &bin, "UInt", size, "Ptr")
    if (!pStream)
        return false
    pBmp := 0, hBmp := 0
    DllCall("gdiplus\GdipCreateBitmapFromStream", "Ptr", pStream, "Ptr*", pBmp)
    if (pBmp) {
        DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", pBmp, "Ptr*", hBmp, "UInt", 0xFFFFFFFF)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", pBmp)
    }
    ObjRelease(pStream)
    if (!hBmp)
        return false
    ok := false
    Loop, 10 {
        if (DllCall("OpenClipboard", "Ptr", 0)) {
            DllCall("EmptyClipboard")
            ok := DllCall("SetClipboardData", "UInt", 2, "Ptr", hBmp, "Ptr") ? true : false   ; 2 = CF_BITMAP
            DllCall("CloseClipboard")
            break
        }
        Sleep, 30
    }
    if (!ok)
        DllCall("DeleteObject", "Ptr", hBmp)
    return ok
}

; Sends one CDP command (not Runtime.evaluate). Returns true when the browser answered without an error.
; Critical: a timer or hotkey must not use the shared socket between a send and its reply.
CDP_Cmd(wsUrl, method, paramsJson) {
    wasCritical := A_IsCritical
    Critical
    result := CDP_Cmd_Locked(wsUrl, method, paramsJson)
    Critical, %wasCritical%
    return result
}

CDP_Cmd_Locked(wsUrl, method, paramsJson) {
    global g_hWs, g_WsUrl, g_CdpId
    Loop, 2 {
        if (!g_hWs || g_WsUrl != wsUrl) {
            if (!CDP_Open(wsUrl, 8000))
                return false
        }
        g_CdpId++
        id := g_CdpId
        payload := "{""id"":" . id . ",""method"":""" . method . """,""params"":" . paramsJson . "}"
        byteLen := StrPut(payload, "UTF-8") - 1
        VarSetCapacity(buf, byteLen, 0)
        StrPut(payload, &buf, byteLen, "UTF-8")
        if (DllCall("winhttp\WinHttpWebSocketSend", "Ptr", g_hWs, "Int", 2, "Ptr", &buf, "UInt", byteLen) != 0) {
            CDP_Close()
            continue
        }
        failed := false
        Loop, 6 {
            cap := 1048576
            VarSetCapacity(acc, cap, 0)
            total := 0
            Loop {
                rd := 0, bt := 0
                err := DllCall("winhttp\WinHttpWebSocketReceive", "Ptr", g_hWs, "Ptr", &acc + total, "UInt", cap - total, "UInt*", rd, "Int*", bt)
                if (err != 0 || bt = 4) {
                    failed := true
                    break
                }
                total += rd
                if (bt = 2 || bt = 0)
                    break
                if (total >= cap) {
                    failed := true
                    break
                }
            }
            if (failed)
                break
            raw := StrGet(&acc, total, "UTF-8")
            try {
                parsed := Jxon_Load(raw)
            } catch {
                continue
            }
            if (IsObject(parsed) && parsed.id = id)
                return IsObject(parsed.result) ? 1 : 0
        }
        CDP_Close()
    }
    return false
}

; Selector for the "Remove file" X on an attachment tile in the composer (document-wide, so a different form never hides it).
WebView_TileSel() {
    return "[aria-label*='emove file'],[aria-label*='emove image'],[aria-label*='emove attachment'],[aria-label*='emove photo'],[data-testid*='remove']"
}

WebView_TileCount(wsUrl) {
    js := "(function(){return String(document.querySelectorAll(""" . WebView_TileSel() . """).length);})()"
    r := Trim(CDP_EvalJS(wsUrl, js, 3000))
    return RegExMatch(r, "^\d+$") ? (r + 0) : 0
}

; True once more attachment tiles exist than before the paste.
WebView_WaitTile(wsUrl, baseCount, maxMs) {
    global g_Abort
    t0 := A_TickCount
    Loop {
        if (g_Abort)
            return false
        if (WebView_TileCount(wsUrl) > baseCount)
            return true
        if (A_TickCount - t0 > maxMs)
            return false
        Sleep, 100
        UI_PumpTick()
    }
}

; For the log: what the last paste event carried and which element got it, plus the focused element now.
WebView_PasteInfo(wsUrl) {
    js := "(function(){var p=window.__skPaste;var a=document.activeElement;var ad=a?(a.tagName+(a.id?'#'+a.id:'')):'none';"
        . "return (p?('files='+p.files+' types='+p.types+' target='+p.target):'no paste event')+' active='+ad;})()"
    return CDP_EvalJS(wsUrl, js, 3000)
}

; One line describing what is inside the composer, for api_debug.log when attaching fails.
WebView_ComposerDump(wsUrl) {
    js := "(function(){var el=document.querySelector('#prompt-textarea')||document.querySelector('div[contenteditable=""true""]')||document.querySelector('textarea');var f=el&&el.closest('form');var root=f||document;var out=[];var all=root.querySelectorAll('*');"
        . "for(var i=0;i<all.length&&out.length<70;i++){var e=all[i];var a=e.getAttribute('data-testid')||e.getAttribute('aria-label')||(e.tagName==='INPUT'?('input:'+e.type+':'+(e.getAttribute('accept')||'')):'');if(a||e.tagName==='IMG')out.push(e.tagName.toLowerCase()+'['+a+']');}"
        . "var ins=document.querySelectorAll('input[type=file]');"
        . "return 'form='+(f?'yes':'no')+' len='+root.innerHTML.length+' fileInputs='+ins.length+' :: '+out.join(' ');})()"
    return CDP_EvalJS(wsUrl, js, 4000)
}

; Saves the screenshot that is about to be sent, so it can be opened and checked by eye.
Vision_SaveDebugJpeg(b64) {
    global g_SetDebug
    if (!g_SetDebug)
        return
    size := 0
    DllCall("crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", StrLen(b64), "UInt", 1, "Ptr", 0, "UInt*", size, "Ptr", 0, "Ptr", 0)
    if (!size)
        return
    VarSetCapacity(bin, size, 0)
    DllCall("crypt32\CryptStringToBinaryW", "WStr", b64, "UInt", StrLen(b64), "UInt", 1, "Ptr", &bin, "UInt*", size, "Ptr", 0, "Ptr", 0)
    try {
        f := FileOpen(A_ScriptDir . "\skydive_last_vision.jpg", "w")
        f.RawWrite(bin, size)
        f.Close()
    }
}

; Waits for ChatGPT to finish the upload. Returns "OK" (thumbnail present, no spinner, two checks in a row),
; "ERR:&lt;message&gt;" when ChatGPT shows an upload error (e.g. "The selected image is invalid"),
; or "TIMEOUT:&lt;last status&gt;" when neither happened within maxMs.
WebView_WaitUploadDone(wsUrl, maxMs) {
    global g_Abort
    js := "(function(){var el=document.querySelector('#prompt-textarea')||document.querySelector('div[contenteditable=""true""]')||document.querySelector('textarea');var root=(el&&el.closest('form'))||document;"
        . "var t=(document.body&&document.body.innerText)||'';"
        . "var m=t.match(/(selected image is invalid|failed to upload|upload failed|unable to upload|couldn.t upload|file is invalid|image is invalid)[^\n]{0,60}/i);"
        . "if(m) return 'ERR:'+m[0];"
        . "var rm=document.querySelectorAll(""" . WebView_TileSel() . """).length;"
        . "var sp=root.querySelector(""[role='progressbar'],.animate-spin,[class*='spinner']"");"
        . "return (sp?'PENDING:':'IDLE:')+rm;})()"
    t0 := A_TickCount
    clean := 0
    st := ""
    Loop {
        if (g_Abort)
            return "ABORT"
        st := Trim(CDP_EvalJS(wsUrl, js, 3000))
        if (SubStr(st, 1, 4) = "ERR:")
            return st
        if (RegExMatch(st, "^IDLE:(\d+)$", mm) && mm1 > 0)
            clean++
        else
            clean := 0
        if (clean >= 2)
            return "OK"
        if (A_TickCount - t0 > maxMs)
            return "TIMEOUT:" . st
        Sleep, 120
        UI_PumpTick()
    }
}

; Puts q in the composer and submits exactly once. Repeated JS calls verify submission before succeeding.
WebView_Send(wsUrl, q) {
    global g_Abort
    static seq := 0
    id := A_TickCount . "-" . (++seq)
    js := "(function(){" . WebView_RepliesJS() . "var id=" . Jxon_Dump(id) . ",q=" . Jxon_Dump(q) . ";"
        . "if(window.__skSent===id)return 'SENT';"
        . "var el=document.querySelector('#prompt-textarea')||document.querySelector('div[contenteditable=\""true\""]')||document.querySelector('textarea');"
        . "if(!el)return 'NO_BOX';"
        . "var stop=document.querySelector('button[data-testid=\""stop-button\""],button[aria-label*=\""Stop generating\""],button[aria-label*=\""Stop streaming\""]');"
        . "var ta=el.tagName==='TEXTAREA';"
        . "var norm=function(t){return (t||'').replace(/[\s\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]+/g,'');};"
        . "var get=function(){return ta?el.value:el.innerText;};"
        . "var submit=function(){var f=el.closest('form');if(f&&f.requestSubmit)f.requestSubmit();else{el.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true,cancelable:true}));el.dispatchEvent(new KeyboardEvent('keyup',{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true}));}};"
        . "if(window.__skPending===id){"
        . "var p=window.__skR(),changed=p.length>(window.__skBeforeCount||0)||(p.length&&window.__skK(p)!==window.__skPrev);"
        . "if(norm(get())!==norm(q)||stop||changed){window.__skSent=id;return 'SENT';}"
        . "if(Date.now()-window.__skPendingAt<1200)return 'WAIT';"
        . "if(window.__skFallback!==id){window.__skFallback=id;window.__skPendingAt=Date.now();submit();return 'WAIT';}"
        . "if(Date.now()-window.__skPendingAt>3000)return 'FAILED';return 'WAIT';}"
        . "if(stop){stop.click();return 'BUSY';}"
        . "if(norm(get())===norm(q)){"
        . "var b=document.querySelector('button[data-testid=\""send-button\""]')||document.querySelector('#composer-submit-button')||document.querySelector('button[aria-label*=\""Send\""]')||(el.closest('form')&&el.closest('form').querySelector('button[type=submit]'));"
        . "var p=window.__skR();window.__skPrev=window.__skK(p);"
        . "window.__skBeforeCount=p.length;window.__skPending=id;window.__skPendingAt=Date.now();"
        . "if(b&&!b.disabled&&b.getAttribute('aria-disabled')!=='true')b.click();"
        . "else{window.__skFallback=id;submit();}return 'WAIT';}"
        . "if(window.__skTry!==id){window.__skTry=id;window.__skN=0;}window.__skN++;"
        . "el.focus();"
        . "var clear=function(){if(ta){Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el),'value').set.call(el,'');el.dispatchEvent(new Event('input',{bubbles:true}));}"
        . "else{document.execCommand('selectAll',false,null);document.execCommand('delete',false,null);}};"
        . "clear();"
        . "if(ta){Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el),'value').set.call(el,q);el.dispatchEvent(new Event('input',{bubbles:true}));return 'TYPED';}"
        . "var lines=q.replace(/\r/g,'').split('\n');"
        . "if(window.__skN<3){"
        . "var h=lines.map(function(l){var e=l.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');return '<p style=\""white-space:pre-wrap\"">'+(e||'<br>')+'</p>';}).join('');"
        . "var dt=new DataTransfer();dt.setData('text/html',h);"
        . "el.dispatchEvent(new ClipboardEvent('paste',{clipboardData:dt,bubbles:true,cancelable:true}));"
        . "}else{"
        . "for(var i=0;i<lines.length;i++){"
        . "if(i)el.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',code:'Enter',keyCode:13,which:13,shiftKey:true,bubbles:true,cancelable:true}));"
        . "if(lines[i])document.execCommand('insertText',false,lines[i]);}}"
        . "return 'TYPED';})()"
    t0 := A_TickCount
    r := ""
    Loop {
        if (g_Abort)
            return false
        r := CDP_EvalJS(wsUrl, js, 5000)
        if (r = "SENT")
            return true
        if (r = "FAILED")
            break
        if (A_TickCount - t0 > 20000)
            break
        Loop, 5 {
            UI_PumpTick()
            Sleep, 30
        }
        fresh := WebView_GetDebugTargetUrl()
        if (fresh != "")
            wsUrl := fresh
    }
    DebugLog("WebView_Send failed, last state=" . r)
    WebView_DumpReply(wsUrl)
    WebView_ClearComposer(wsUrl)   ; never leave a draft behind
    return false
}

WebView_AskAI(promptText, imgB64 := "") {
    global g_Abort, g_LastReturnedReply, AI_URL, g_StreamActive
    DebugLog("AskAI: begin")
    wsUrl := WebView_EnsureRunning()
    DebugLog("AskAI: page target found=" . (wsUrl != ""))
    if (wsUrl = "")
        return ""

    ; Capture baseline assistant node count & last text safely (avoid AHK "" + 0 == "")
    visJs := "try{if(!window.__skv){window.__skv=1;Object.defineProperty(document,'hidden',{get:function(){return false},configurable:true});Object.defineProperty(document,'visibilityState',{get:function(){return 'visible'},configurable:true});document.hasFocus=function(){return true};document.addEventListener('visibilitychange',function(e){e.stopImmediatePropagation()},true);window.addEventListener('blur',function(e){e.stopImmediatePropagation()},true);}}catch(e){};window.__skb=function(force){try{var t=Date.now();if(!force&&t-(window.__skt||0)<350)return;window.__skt=t;var els=document.querySelectorAll('main *');for(var i=0;i<els.length;i++){var e=els[i];if(e.scrollHeight>e.clientHeight+40){var o=getComputedStyle(e).overflowY;if(o==='auto'||o==='scroll')e.scrollTop=e.scrollHeight;}}window.scrollTo(0,document.body.scrollHeight);}catch(x){}};"
    helperJs := "var __mk=" . Jxon_Dump(SubStr(promptText, -60)) . ";" . visJs . WebView_GetAssistantJS()
    baseCountJs := helperJs . "return String(getNodes().length);})()"
    bcRaw := Trim(CDP_EvalJS(wsUrl, baseCountJs, 3000))
    baseCount := RegExMatch(bcRaw, "^\d+$") ? (bcRaw + 0) : 0

    baseTextJs := helperJs . "var ns=getNodes();return ns.length?pickText(ns[ns.length-1]):'';})()"
    baseCount := 0, baseLastText := ""   ; the previous reply is excluded by its id (__skPrev)

    ; Context window full already showing? Start a fresh chat first so the send can succeed.
    fullNow := Trim(CDP_EvalJS(wsUrl, "String((document.body.innerText||'').indexOf('Context window full')>=0)", 3000))
    if (fullNow = "true") {
        if (!WebView_NewChat(wsUrl))
            return ""
        wsUrl := WebView_EnsureRunning()
    }
    if (!WebView_Send(wsUrl, promptText)) {
        ; send failed - maybe the context filled up meanwhile: start a fresh chat and retry once
        stillFull := Trim(CDP_EvalJS(wsUrl, "String((document.body.innerText||'').indexOf('Context window full')>=0)", 3000))
        if (stillFull = "true") {
            if (!WebView_NewChat(wsUrl))
                return ""
            wsUrl := WebView_EnsureRunning()
            if (!WebView_Send(wsUrl, promptText))
                return ""
        } else if (g_Abort || !WebView_Send(wsUrl, promptText))   ; not sent: retry once
            return ""
    }
    DebugLog("AskAI: prompt sent")
    CDP_EvalJS(wsUrl, visJs . "try{window.__skb(true)}catch(e){}", 3000)

    ; Poll for a brand-new assistant message (count increase OR changed last text)
    pollJs := helperJs
        . "if((document.body.innerText||'').indexOf('Context window full')>=0)return '__FULL__';"
        . "try{__skb();}catch(e){};var ns=getNodes();"
        . "var count=ns.length;"
        . "if(!count) return '';"
        . "var txt=pickText(ns[count-1]);"
        . "if(!txt) return '';"
        . "var busy=!!document.querySelector('button[data-testid=""stop-button""], button[aria-label*=""Stop""]');var la=window.__skR(),lm=la.length&&la[la.length-1].closest('[data-message-complete=false]');if(lm)busy=true;"
        . "return (busy?'__BUSY__':'') + count + '|' + txt;"
        . "})()"

    lastText := ""
    stableTicks := 0
    raw := ""
    tWait := A_TickCount
    tLog := A_TickCount
    lastStreamTxt := "", lastStreamTick := 0, streamEnded := false
    Loop, 2400 {
        if (g_Abort) {
            Stream_Finish("")
            return ""
        }
        if (A_TickCount - tWait > 150000)
            break
        if (Mod(A_Index, 3) = 0)
            UI_PumpTick()
        if (g_StreamActive) {
            ; keep the streaming animation at ~60fps between polls
            Sleep, 8
            UI_StreamTick()
            Sleep, 8
            UI_StreamTick()
            Sleep, 8
        } else
            Sleep, 30

        ; Refresh CDP target URL only occasionally / when reads keep failing
        if (Mod(A_Index, 40) = 0 || (raw = "" && Mod(A_Index, 12) = 0)) {
            freshWs := WebView_GetDebugTargetUrl()
            if (freshWs != "")
                wsUrl := freshWs
        }

        raw := CDP_EvalJS(wsUrl, pollJs, 4000)
        if (A_TickCount - tLog > 10000) {
            tLog := A_TickCount
            DebugLog("AskAI: waiting, read=" . SubStr(raw, 1, 120))
            WebView_DumpReply(wsUrl)
        }
        if (raw = "")
            continue

        if (raw = "__FULL__") {
            ; chat is full: start a new chat, then send this same prompt there
            static ctxRetries := 0
            if (ctxRetries >= 2) {
                ctxRetries := 0
                Stream_Finish("")
                return ""
            }
            ctxRetries++
            Stream_Finish("")
            if (!WebView_NewChat(wsUrl))
                return ""   ; do not resend into the same full chat
            res := WebView_AskAI(promptText, imgB64)
            ctxRetries := 0
            return res
        }

        isBusy := (SubStr(raw, 1, 8) = "__BUSY__")
        body := isBusy ? SubStr(raw, 9) : raw
        sepPos := InStr(body, "|")
        if (!sepPos)
            continue
        curCount := SubStr(body, 1, sepPos - 1) + 0
        clean := Trim(SubStr(body, sepPos + 1))
        if (clean = "")
            continue

        ; Reject unchanged baseline reply from before we sent the prompt
        ; Must be a new reply: node count grew, or text differs from pre-send baseline
        if (curCount <= baseCount && clean = baseLastText)
            continue

        ; Instant NEED_SCREEN (whole reply is just the token)
        if (RegExMatch(clean, "i)^NEED_SCREEN[.!\s]*$"))
            return "NEED_SCREEN"

        ; Live-stream the spoken (natural-language) part into the card as ChatGPT types it
        visT := Stream_Visible(clean)
        if (visT != "" && visT != lastStreamTxt && A_TickCount - lastStreamTick >= 60) {
            lastStreamTick := A_TickCount
            lastStreamTxt := visT
            UI_StreamUpdate(visT, false)
        }

        if (clean = lastText) {
            stableTicks++
            if (stableTicks >= 4 && !streamEnded && lastStreamTxt != "") {   ; regardless of isBusy: start the exit now
                streamEnded := true
                Stream_Finish(clean)   ; ball starts its exit right away instead of freezing in the card
            }
            ; Guard against grabbing a half-streamed reply: short text with no command marker must stay stable much longer
            needTicks := (StrLen(clean) < 70 && !RegExMatch(clean, "i)(DO:|DONE:|NEED_SCREEN)")) ? 20 : 8
            if (!isBusy && stableTicks >= needTicks) {
                Stream_Finish(clean)
                return clean
            }
            if (isBusy && stableTicks >= 90) {
                Stream_Finish(clean)
                return clean
            }
        } else {
            lastText := clean
            stableTicks := 0
            streamEnded := false
        }
    }
    if (lastText != "" && lastText != baseLastText) {
        Stream_Finish(lastText)
        return lastText
    }
    WebView_DumpReply(wsUrl)
    DebugLog("WebView_AskAI: no reply found. Page: " . CDP_EvalJS(wsUrl, "location.href+' roles='+document.querySelectorAll('[data-message-author-role]').length+' bodies='+document.querySelectorAll('[data-response-body]').length+' markdown='+document.querySelectorAll('.markdown').length", 3000))
    Stream_Finish("")
    return ""
}

; ============================================================================
; 5. AGENT MACRO-ACTION LOOP
; ============================================================================

UI_RenderShort(rawIn, isDiffIn) {
    uiCombined := ""
            uiPriority := ""
            uiOther := ""
            uiText := ""
            nPrio := 0, nOther := 0, nTxt := 0
            maxPrio := 25, maxOther := 75, maxTxt := 60
            rawUiText := rawIn
            Loop, Parse, rawUiText, `n
            {
                if (RegExMatch(A_LoopField, "i)\|(Back|Forward|Reload|Home|Minimize|Maximize|Restore|Close|New tab|Search tabs|Address and search bar|Extensions|Bookmark this tab|Show side panel|Customize and control|Google Chrome|Microsoft Edge|Tab actions|Split screen|Copilot)\b"))
                    continue
                if (A_LoopField = "" || A_LoopField = "NO_CHANGE" || A_LoopField = "DIFF:")
                    continue
                parts := StrSplit(A_LoopField, "|")
                roleP := parts[2]
                maxLabel := (roleP = "Edit" || roleP = "Doc") ? 600 : ((roleP = "Txt") ? 120 : 48)
                cleanItem := parts[1] . " " . roleP . " " . SubStr(parts[3], 1, maxLabel) . " (" . parts[4] . ")"
                if (roleP = "Edit" || roleP = "Combo" || roleP = "Doc") {
                    if (nPrio < maxPrio) {
                        uiPriority .= (uiPriority != "" ? ", " : "") . cleanItem
                        nPrio++
                    }
                } else if (roleP = "Txt") {
                    if (nTxt < maxTxt) {
                        uiText .= (uiText != "" ? ", " : "") . cleanItem
                        nTxt++
                    }
                } else {
                    if (nOther < maxOther) {
                        uiOther .= (uiOther != "" ? ", " : "") . cleanItem
                        nOther++
                    }
                }
            }
            uiCombined := uiPriority
            if (uiOther != "")
                uiCombined .= (uiCombined != "" ? ", " : "") . uiOther
            if (uiText != "")
                uiCombined .= (uiCombined != "" ? "`nText elements: " : "") . uiText
            if (uiCombined = "" && !isDiffIn)
                uiCombined := SubStr(RegExReplace(rawIn, "[\r\n|]+", " "), 1, 1200)
    return uiCombined
}

Agent_Run(userGoal) {
    global g_PsVisible
    global g_Running, g_Abort, g_AgentState, g_TargetHwnd, g_StepCount, g_ShowDots
    global g_PrevUITree, g_NoChangeStreak, g_LastBytes, g_LastMs, g_TotalBytes, g_OcrInFlight

    if (g_Running) {
        Agent_Stop("Interrupted for new task")
        Sleep, 80
    }
    g_Running := true
    g_Abort := false
    g_StepCount := 0
    if (!g_WebViewMode && API_KEY != "")
        g_LastVisSig := ""   ; API: images are not kept in history
    g_OcrInFlight := false
    g_NoChangeStreak := 0
    g_TotalBytes := 0
    g_AgentState := "thinking"
    UI_RenderOrb()
    ; let the thinking transition animate before the first blocking capture
    Loop, 3 {
        UI_PumpTick()
        Sleep, 16
    }
    global g_Partial, g_VisStatic, g_ModelScreenBlock, g_ScreenThisTurn, g_LastScreenSig, g_LastOcrSent, g_LastVisSig, g_VisThisTask, g_VisEverUsed, g_VisRetryNote, g_SessionReady, g_LastDoChain, g_PsOut, g_SameChainCount, g_RulesSent, g_MsgSinceRules, g_PsBlock, g_LastPsBlock, g_GoalMsg, g_SentGoal, g_Goal, g_Buf, g_SentLen

    g_GoalMsg := ""
    g_VisThisTask := false
    g_VisRetryNote := ""
    g_LastDoChain := ""
    g_LastPsBlock := ""
    g_PsBlock := ""
    g_PsOut := ""
    g_SameChainCount := 0
    g_LastVisSig := ""
    g_LastVisSig := ""
    DebugLog("Agent_Run start; webviewMode=" . g_WebViewMode . " apiKeyLen=" . StrLen(API_KEY) . " model=" . API_MODEL)
    if ((g_WebViewMode || API_KEY = "") && !g_SessionReady)
        g_SessionReady := WebView_StartSession()

    maxSteps := 2147483647
    waitNudges := 0
    wantScreen := true   ; screen (UIA + OCR) is sent with the very first prompt: no NEED_SCREEN round trip
    wantVision := false
    needRetry := 0
    outputOnly := false   ; true = next prompt carries only ps/getclip output, no screen
    while (g_Running && !g_Abort && g_StepCount < maxSteps) {
        if (g_Queue.Length()) {
            userGoal .= Chat_Drain()
            g_Goal := userGoal
            g_SameChainCount := 0, needRetry := 0
        }
        g_StepCount++
        g_AgentState := "thinking"
        g_ShowDots := !g_Partial
        UI_RenderOrb()
        if (g_ShowDots)
            UI_RenderThinkingDots()

        tStart := A_TickCount
        uia := {text: "", count: 0, changed: false}
        cached := ""
        cropB64 := ""

        if (wantScreen && !outputOnly) {
            ; Silent state via orb glow
            UI_PumpTick()
            forceFull := (g_PrevUITree = "" || Mod(g_StepCount, 6) = 0)
            cached := g_StepCount = 1 ? Screen_Cached(g_TargetHwnd) : ""
            uia := UIA_CaptureTree(g_TargetHwnd, forceFull, cached)
            UI_PumpTick()
            if (wantVision) {
                cropB64 := Vision_CaptureTargetJpegB64(g_TargetHwnd)
                if (cropB64 != "")
                    g_VisThisTask := true, g_VisEverUsed := true
                wantVision := false
            }
        } else {
            ; Silent state via orb glow
        }

        WinGetTitle, activeTitle, ahk_id %g_TargetHwnd%
        if (StrLen(activeTitle) > 60)
            activeTitle := SubStr(activeTitle, 1, 60)

        g_ScreenThisTurn := (wantScreen && !outputOnly)
        sendRules := false
        ; Detailed, clear instructions tailored for ChatGPT (pure chat, zero search fallback!)
        if (!wantScreen) {
            sysPrompt := "You are Skydive, a Windows desktop assistant that can see and control the user's PC through AutoHotkey. Never say you can't access the screen or apps. You cannot hear audio: no microphone, speakers or sound input is available to you, so never claim to hear or listen to anything.`n"
                . "Active window: " . activeTitle . "`n"
                . "Earlier messages in this chat are context: the user may follow up on them ('do that again', 'the second one', 'now close it'). Answer only the request below.`n"
                . "User request: " . userGoal . "`n"
                . "Reply with exactly one of these:`n"
                . "1) Greeting, chat or general question: ONE short natural sentence in the user's language. Nothing else: no labels, no DONE, no commands. Keep spoken replies under 45 words (max 280 characters, 1-3 short sentences) so the on-screen card never truncates.`n"
                . "2) Needs reading, clicking or typing in any app or window: the single word NEED_SCREEN`n"
                . "3) Launching a new app or website: DO: open <app_or_url>"
        } else {
            uiShort := ""
            if (!outputOnly) {
            uiCombined := UI_RenderShort(uia.isDiff ? uia.added : uia.text, uia.isDiff)
            uiPreOcr := uiCombined
            ; Gap-focused OCR: only scans window regions not already covered by UIA, then merges
            ; by screen position so OCR lines duplicating UIA elements are dropped to save tokens.
            tOcr := A_TickCount
            ocrRaw := IsObject(cached) ? cached.ocr : OCR_CaptureWindowRegions(g_TargetHwnd, g_UIA_Map)
            ocrData := Perception_MergeOcrWithUia(ocrRaw, g_UIA_Map)
            ocrMs := A_TickCount - tOcr
            WinGetPos, dbgX, dbgY, dbgW, dbgH, ahk_id %g_TargetHwnd%
            dbgOcr := A_Hour ":" A_Min ":" A_Sec "." A_MSec " win=" . activeTitle . " (" . dbgX . "," . dbgY . " " . dbgW . "x" . dbgH . ") ms=" . ocrMs . " raw=" . StrLen(ocrRaw) . " merged=" . StrLen(ocrData) . "`r`n"
                . (ocrData != "" ? ocrData : "(EMPTY/DEDUPED OCR)") . "`r`n---`r`n"
            if (g_SetDebug)
                FileAppend, %dbgOcr%, %A_ScriptDir%\ocr_debug.txt, UTF-8
            if (ocrData != "" && !(uia.isDiff && ocrData = g_LastOcrSent))
                uiCombined .= "`nOCR (unique text@x,y): " . RegExReplace(ocrData, "[\r\n|]+", " | ")
            g_LastOcrSent := ocrData
            modelRaw := uia.isDiff ? UI_RenderShort(uia.text, false) : uiPreOcr
            g_ModelScreenBlock := "Screen elements (input boxes listed first):`\n" . modelRaw . (ocrData != "" ? "`\nOCR (unique text@x,y): " . RegExReplace(ocrData, "[\r\n|]+", " | ") : "")
            uiShort := uiCombined
            }
            ; Repeat rules every 3rd message only when logged out (anonymous ChatGPT forgets after ~3 turns); signed-in chats receive rules once
            global g_WebLoggedIn
            if (!g_RulesSent && (g_WebViewMode || API_KEY = ""))
                WebView_IsLoggedIn()
            cont := g_RulesSent && InStr(g_SentGoal, "(still typing)") && InStr(userGoal, g_SentGoal) = 1 && StrLen(userGoal) > StrLen(g_SentGoal)
            sendRules := (!g_RulesSent || needRetry > 0 || (g_MsgSinceRules >= 3 && !cont && !g_Partial))
            rulesText := "You are Skydive, a Windows desktop assistant controlling the user's PC through AutoHotkey. Messages list the live screen. Never mention element lists, ids, OCR or data, and never reply NEED_SCREEN. You cannot hear audio: no microphone, speakers or sound input is available to you, so never claim to hear or listen to anything.`n"
                . "You CAN create, edit, read and run files and programs with the ps command inside DO: (never as a tool call). Never say you cannot save files or tell the user to do it manually.`n"
                . "Earlier messages are context for follow-ups. Each message ends with 'User Prompt:' holding the current task. Work only on the latest one until it is finished.`n"
                . "Reply with exactly ONE of:`n"
                . "1) Greeting, chat, or a 'say/tell' something to you with NO target app: one short sentence. No DO, no DONE, never type it into an app.`n"
                . "2) Actions: whenever the user asks you to DO something to their PC (move/click the mouse, type, open, close, scroll, draw, play, change anything) you MUST start your reply with EXACTLY ONE line 'DO: cmd || cmd || ...'. This ALWAYS beats rule 1 and rule 3: an action request is NEVER chat. NEVER reply only 'Sure', 'Ok', 'Moving it now', 'I will do that' or a CARD/DONE line when an action was requested: those do nothing. If any part of the task needs the PC, the reply MUST contain DO:.`n"
                . "3) 'DONE: <the actual answer or text asked for, or a 3-7 word summary>' ONLY for a verified completion or a question that truly needs no PC action. No DO. Never use DONE for an action you have not performed yet.`n"
                . "4) Show every answer as a card: CARD: auto | <text> (auto keeps it clear of the orb, the bar and other cards) or CARD: x,y | <text> with real screen pixels. Plain unboxed replies are not allowed; a DONE: answer is shown as a card too. To point at something use CALLOUT: x1,y1,x2,y2 | <label> (real pixels, an outline around that area). Cards are about 300px wide and must never overlap.`n"
                . "Card rule: Cards are for answers or status only. NEVER put DO:, DONE:, or a DO chain inside a card (not even 'CARD: auto | DO: click 52'). Actions must always be on their own exact first line 'DO: cmd || cmd || ...', and only final answers or summaries go in a CARD: or DONE: line.`n"
                . "Plain text only, no markdown or bullets. The only code block allowed is the one for bare ps. Spoken replies: under 45 words, max 280 characters.`n"
                . "SPEED: put ALL predictable steps in ONE chain. Do not read the screen between steps you can already plan. Put RS mid-task only when the next action depends on content you cannot see yet.`n"
                . "TARGETS: for an item with a stable id in Screen elements or OCR use click/dclick/rclick/hover <id>. For one that may move or change name, or that only appears after an earlier step (scroll, open a menu), use click/dclick/rclick/hover 'label' in the SAME chain instead of RS. Use <x> <y> only when there is no id or label.`n"
                . "VERIFY: put RS at the end ONLY when text, dialogs, files, or persistent UI state must be read back. For transient/game/media actions (piano/rhythm keys, hold, audio, animations), omit RS and after the chain runs, reply DONE: <3-7 words>. Never write DONE: in the same reply as DO:. Reply DONE: only after a fresh screen (or ps/getclip output) proves EVERY part of the goal when verification applies. Never assume success.`n"
                . "A chain ending in RS returns the fresh screen. A ps or getclip chain without it returns only the output. RS must be the last command, and your reply stops right after it.`n"
                . "Commands (chain with ||):`n"
                . "click|dclick|rclick <id>  (id MUST be an exact element number from Screen elements, never a task or card number)`n"
                . "click|dclick|rclick|hover '<label>' [@x,y]  (quotes required; scans the screen when the command runs. An exact label wins, otherwise a close match. @x,y picks the nearest of several; without it nothing is done when two match equally)`n"
                . "click|dclick|rclick <x> <y>  (click, double, right click at coordinates from OCR (text@x,y), for canvas or unlisted controls)`n"
                . "type <text>  (\n for line breaks, never a real newline in the DO line)`n"
                . "key <keys>  (use literal key names and combinations: CTRL+TAB, CTRL+SHIFT+TAB, ALT+F4, CTRL+SHIFT+ESC, WIN (opens Start), WIN+R, CTRL+ALT+DELETE, SHIFT+DELETE, {Enter}, {Tab}, {Right}; never use AHK modifiers ^, !, or #)`n"
                . "scroll up|down [ticks] [at x,y], hscroll left|right [ticks] [at x,y]  (at x,y = the pane to scroll; default: current cursor)`n"
                . "open <app_or_url>, focus <window title>, sleep <ms>`n"
                . "drag <from> <to>, hover <id|x,y>, mclick <id|x,y>  (drag points are ids or x,y)`n"
                . "look <dx> <dy>  (relative mouse turn in 3D games), hold <key> <ms>  (always use for game movement), hold <key1>+<key2> <ms>  (presses several keys at once, e.g. hold w+shift 400 or hold w+d 300)`nIn a 3D game: move the camera only with look (never click or drag: a click outside the game window steals focus and the camera does not move).`n"
                . "getclip  (reads clipboard). For exact full text of a document, editor, code file or long page use: key CTRL+A || sleep 80 || key CTRL+C || sleep 120 || getclip`n"
                . "ps <one-liner>  (bare, not quoted, hidden, 30s max, output returns to you). ps ALONE runs the ONE fenced code block in your reply: use it for long or multi-line code and writing files (@' ... '@ here-strings). Use the Folder path line as default folder, find unknown paths with ps.`n"
                . "WAIT  (last resort: use 'DO: WAIT' only when no useful safe step can be taken at all. The user types in parts while you work.)`n"
                . "HIGHEST PRIORITY, overrides rules 1-3: text marked (still typing) is an unfinished sentence. ACT EARLY: as soon as any part of it implies a step that is safe and easy to undo (open, focus, scroll, hover), do that step now, then add WAIT for the rest. Reply with exactly DO: WAIT only when no such step exists. Never guess missing text to type, and never send, delete, buy or submit from unfinished text.`n"
                . "Examples: ok so i was thinki (still typing) -> DO: WAIT`n"
                . "open up minecraft and (still typing) -> DO: open minecraft || WAIT`n"
                . "go to youtube and search for (still typing) -> DO: open https://youtube.com || WAIT`n"
                . "Lines starting 'User (new):' arrived mid-task: the newest wins. If they ask a question, answer briefly AND still give a DO line (next step or WAIT).`n"
                . "RS  (waits, then sends new screen text)`n"
                . ((!g_WebViewMode && API_KEY != "") ? "RSV  (last command: sends you a short live view as one image of one or more frames. Big top frame marked CURRENT is the screen now; any small frames below are the past, numbered from OLDEST, left to right, top to bottom. Compare them to see motion and whether your actions worked. With no motion you get only the CURRENT frame. Take coordinates ONLY from the CURRENT frame's yellow grid (REAL screen coordinates). REQUIRED before DONE: for anything visual. You do not remember earlier screenshots, so their coordinates are stale: take a new one first.)`n" : "")
                . "Screen elements and OCR show only named controls and text, not shapes, colors, pictures, games or layout, so absence there is not proof. Anything about looks or visual presence (including 'do you see') needs RSV before you answer.`n"
                . "Never click New chat or Reset unless asked.`n"
                . "Examples:`n"
                . "ms paint is open. draw me a box -> DO: drag 750,300 950,300 || drag 950,300 950,500 || drag 950,500 750,500 || drag 750,500 750,300 || drag 850,220 1050,220 || drag 1050,220 1050,420 || drag 1050,420 850,420 || drag 850,420 850,220 || drag 750,300 850,220 || drag 950,300 1050,220 || drag 950,500 1050,420 || drag 750,500 850,420   (the commands run first; you get a result back; only then write DONE:)`n"
                . "ms paint is open, clear the canvas -> DO: click <center x,y of the canvas from the screen> || key CTRL+A || key DELETE || RS   (click the canvas first so Paint has focus, then select all and delete)`n"
                . ((!g_WebViewMode && API_KEY != "") ? "ms paint is open, draw me a square -> DO: RSV   then DO: click <shape square button x,y from the screenshot> || drag 750,300 850,400 || RS   (the button is found in the screenshot, then one diagonal drag draws the square)`n" : "")
                . "search cats -> DO: click 12 || sleep 150 || type cats || key Enter || RS`n"
                . "save a note and open it -> DO: ps || open C:\Users\me\note.txt || RS   (plus one code block: Set-Content -Path C:\Users\me\note.txt -Value 'hello')`n"
                . "free disk space -> DO: ps Get-PSDrive C   then DONE: C: has 120 GB free`n"
                . "heart icon not listed -> DO: RSV   then DO: click 17 || RS`n"
                . "close notepad -> DO: focus Notepad || key ALT+F4 || sleep 200 || key {Right} || key Enter || RS   (that answers Don't save. Use CTRL+S instead of {Right} if the text looks important)`n"
                . ((!g_WebViewMode && API_KEY != "") ? "look at how fast i type -> Go ahead! I will look at how fast you type.`nDO: sleep 3000 || RSV   (that is only the opening: after the live view arrives, reply DONE: with what you saw, e.g. how much text appeared across the frames)`n" : "")
                . "open notepad and write hello -> DO: open notepad || type hello || RS`n"
                . "search youtube for lofi -> DO: open https://www.youtube.com/results?search_query=lofi || RS   (a direct URL beats clicking a search box)`n"
                . "turn on dark mode -> DO: open ms-settings:colors || RS   (go straight to the settings page, then click the control on the new screen)`n"
                . "what page am i on -> DO: key CTRL+L || sleep 80 || key CTRL+C || sleep 120 || key {Esc} || getclip`n"
                . "fill the form -> DO: click 4 || type John Smith || key {Tab} || type john@example.com || RS   (Tab moves between fields; do not submit unless asked)`n"
                . "two buttons keep swapping names, click Save -> DO: click 'Save' || RS`n"
                . "click Accept at the bottom of the page -> DO: scroll down 10 || click 'Accept' || RS`n"
                . "your last click changed nothing -> never repeat it: close a blocking popup with key {Esc}, scroll, or use the keyboard (key {Tab}, key Enter)`n"
                . "move in a game -> DO: hold w 500 || hold a 500 || RSV`n"
            if (g_PsVisible)
                rulesText := PsVisible_Rules(rulesText)
            ; Unchanged-screen check: same screen as the last read means the last actions had no visible effect
            screenSame := false
            if (wantScreen && !outputOnly) {
                ; text and image compared separately, so a failed image request never poisons the text check
                textSig := Skydive_Sig(uia.text . "|" . ocrData)
                visSig := (cropB64 != "") ? Skydive_Sig(cropB64) : ""
                screenSame := (g_LastScreenSig != "" && textSig = g_LastScreenSig && (cropB64 = "" || visSig = g_LastVisSig))
                g_LastScreenSig := textSig
                if (cropB64 != "")
                    g_LastVisSig := visSig
                if (screenSame)
                    cropB64 := ""   ; do not resend an identical image
            }
            ctxPart := ""
            fp := Explorer_GetPath(g_TargetHwnd)
                ctxPart .= (needRetry > 0 ? "You already have the screen: act now.`n" : "")

                ctxPart .= "Active window: " . activeTitle . "`n"
                ctxPart .= "Reply limit: spoken text max 280 characters, 1-3 short sentences.`n"
                ctxPart .= (fp != "" ? "Folder path: " . fp . "`n" : "")
                ctxPart .= (g_LastDoChain != "" ? "You already executed this chain (never repeat it): " . SubStr(g_LastDoChain, 1, 400) . "`nYou asked for the result, so " . (outputOnly ? "only the output is listed below (no screen)" : "the fresh screen is listed below" . (g_PsOut != "" ? ", and PowerShell output follows it" : "")) . ". Continue with NEW commands only if the goal needs more; when the goal is finished reply DONE: <3-7 words> or end your chain without RS.`n" : "")
                ctxPart .= (outputOnly ? "" : (screenSame ? (g_LastDoChain != "" ? "Screen UNCHANGED since your last RS: your last actions had no visible effect. Do not repeat them. Try a different approach, or reply DONE: if the goal is finished.`n" : "Screen UNCHANGED since your last RS. It is the same as before, so use what you already know.`n") : (uia.isDiff && uia.added = "" && uia.removed = 0 && uiShort = "" ? "Screen elements are unchanged since your last RS. Only the attached screenshot is new.`n" : uia.isDiff ? "Screen CHANGED since your last RS." . (uia.removed > 0 ? " Gone: " . uia.removedText . (uia.removed > 10 ? "; +" . (uia.removed - 10) . " more" : "") . "." : "") . " Only new or changed elements are listed, everything else is as before:`n" . uiShort . "`n" : "Screen elements (input boxes listed first):`n" . uiShort . "`n")))
                ctxPart .= (cropB64 != "" && g_VisStatic ? "No motion during the last 2 seconds, so only the CURRENT screen is attached (this alone does not mean your actions failed). Its yellow grid labels are REAL screen coordinates: use 'click <x> <y>' directly. Numbered badges are element ids.`n" : "")
                ctxPart .= (cropB64 != "" && !g_VisStatic ? "Live view attached: big top frame = CURRENT, small frames = past (1 oldest to 4). Act on CURRENT only. Its yellow grid labels are REAL screen coordinates: read x,y off them and use 'click <x> <y>' directly (never raw image pixel positions). Numbered badges are element ids.`n" : "")
                ctxPart .= (cropB64 != "" ? "The cloud orb, dark cards and typing pill are your own UI: ignore them.`n" : "")
                ctxPart .= (g_PsOut != "" ? "Command results:`n" . g_PsOut . "`n" : "")
            if (g_VisRetryNote != "") {
                ctxPart .= g_VisRetryNote . "`n"
                g_VisRetryNote := ""
            }
            ; Continuation after RS / ps / getclip: the model already has the user prompt in the chat, so send only the fresh screen/output
            if (cont && (g_WebViewMode || API_KEY = ""))
                ctxPart .= "`nUser (continued): " . LTrim(SubStr(userGoal, StrLen(g_SentGoal) + 1), "`n")
            else
                ctxPart .= "`nUser Prompt: " . userGoal
            if (g_Partial)
                ctxPart .= "`n[The user is still typing. Do any safe step that is already implied now, then WAIT. Reply only DO: WAIT if there is none.]"
            sysPrompt := (sendRules ? rulesText . "`n" : "") . ctxPart
        }

        ; Unique tail per prompt so reply detection never matches an older identical prompt
        if (g_WebViewMode || API_KEY = "") {
            sysPrompt := StrReplace(sysPrompt, "RSV", "RS")
            sysPrompt := WebView_FixRules(sysPrompt)
        }
        if (FAST_MODE && sendRules)
            sysPrompt := FastRules(sysPrompt)
        if (g_PsVisible)
            sysPrompt := Visible_Rules(sysPrompt)
        sysPrompt .= " [ref " . A_TickCount . "]"
        payloadBytes := StrPut(sysPrompt, "UTF-8") - 1
        g_LastBytes := payloadBytes
        g_TotalBytes += payloadBytes

        ; Silent state via orb glow
        ; ChatGPT WebView when webviewMode=true (or no API key); otherwise the API
        if (!g_WebViewMode && API_KEY != "")
        {
            ; a bare greeting is sent without the screen, so there is nothing to click or type into
            if (g_LastDoChain = "" && RegExMatch(Trim(userGoal), "i)^(hi|hii+|hello|hey|yo|sup|thanks|thank you|good (morning|afternoon|evening|night))( there| skydive| bro)?[\s!.?]*$"))
                rawJson := Api_AskAI("You are Skydive, a friendly desktop assistant. Reply to the user in one short sentence. Plain text only. Never output DO or DONE.", userGoal)
            else
            {
                apiRules := FAST_MODE ? FastRules(rulesText) : rulesText
                if (g_PsVisible)
                    apiRules := Visible_Rules(apiRules)
                rawJson := wantScreen ? Api_AskAI(apiRules, ctxPart, cropB64) : Api_AskAI("", sysPrompt)
            }
        }
        else
            rawJson := WebView_AskAI(sysPrompt, "")
        g_LastMs := A_TickCount - tStart
        DebugLog("AI returned after " . g_LastMs . "ms, abort=" . g_Abort . ": " . SubStr(rawJson, 1, 200))

        g_PartialInFlight := false   ; the AI answered: the next partial may be sent
        if (g_Abort)
            break

        if (rawJson = "") {
            Agent_Stop((!g_WebViewMode && API_KEY != "") ? "API request failed: see api_debug.log" : "ChatGPT busy or loading (Ctrl+Alt+B)")
            return
        }
        g_SentGoal := userGoal
        if (sendRules) {
            g_RulesSent := true
            g_MsgSinceRules := 1
        } else
            g_MsgSinceRules++
        outputOnly := false

        cmd := ""
        if (SubStr(Trim(rawJson), 1, 1) = "{") {
            try cmd := Jxon_Load(rawJson)
        }
        if (!IsObject(cmd)) {
            ; 0) A fenced code block in the reply is PowerShell for a bare "ps" in the DO chain: pull it out of the reply
            g_PsBlock := Agent_ExtractCodeBlock(rawJson)
            rawJson := RegExReplace(rawJson, "i)\bDO:[ \t]*\R\s*(?!``)", "DO: ")   ; "DO:" with the command on the next line
            rawJson := Agent_JoinDoLines(rawJson)
            ; Cards never contain executable commands. Repair malformed model output instead of showing it as a card.
            rawJson := RegExReplace(rawJson, "im)^CARD:[ \t]*(?:auto|[-\d]+,[\-\d]+)[ \t]*\|[ \t]*(DO:[^\r\n]*)$", "$1")
            rawJson := RegExReplace(rawJson, "im)^CARD[ \t]+(?:auto|[-\d]+,[\-\d]+)[ \t]*\|[ \t]*(DO:[^\r\n]*)$", "$1")
            ; plain "Done." / "Done. <summary>" after a DO chain means DONE:
            plainDone := false
            if (RegExMatch(rawJson, "i)DO:[ \t]*\S")) {
                rawJson := RegExReplace(rawJson, "im)^[ \t]*Done\b(?:[.!]+|(?=[ \t]*$))[ \t]*", "DONE: ", n1)
                rawJson := RegExReplace(rawJson, "im)^([ \t]*DO:[^\r\n]*?)[ \t]*\|\|[ \t]*Done\b(?!:)[.!]*[ \t]*([^|\r\n]*)$", "$1`nDONE: $2", n2)
                rawJson := RegExReplace(rawJson, "im)^([ \t]*DO:(?![^\r\n]*\btype\b[^|\r\n]*$)[^\r\n]*?)[ \t]+Done[.!]+[ \t]*$", "$1`nDONE: ", n3)
                plainDone := (n1 + n2 + n3 > 0)
            }
            ; webview has no vision: treat RSV as RS (no rules resend)
            if (g_WebViewMode || API_KEY = "")
                rawJson := RegExReplace(rawJson, "i)\bRSV\b", "RS")
            ; 1) If AI requested screen inspection
            if ((RegExMatch(rawJson, "i)\b(NEED_SCREEN|RSV|RS)\b") || RegExMatch(rawJson, "i)(share a screenshot|upload a screenshot|cannot see your screen|can't see your screen|cannot interact with your screen|can't interact with your screen|أرسل لقطة شاشة|مشاركة لقطة شاشة)")) && !RegExMatch(rawJson, "im)DO:\s*\S") && !RegExMatch(rawJson, "im)^\s*DONE:") && g_StepCount < maxSteps) {
                if (RegExMatch(rawJson, "i)\bRSV\b") && !g_WebViewMode && API_KEY != "")
                    wantVision := true
                needRetry++
                if (needRetry > 3) {
                    Agent_Stop("Model keeps asking for screen")
                    return
                }
                wantScreen := true
                outputOnly := false
                continue
            }
            needRetry := 0   ; a reply that is not a screen request ends the streak

            ; 2) Check for compact DO: action commands (supports chaining with ||)
            if (RegExMatch(rawJson, "i)DO:[ \t]*([^\r\n]+)", doMatch)) {
                doChain := Trim(RegExReplace(doMatch1, "i)\s*\bDONE:.*$", ""))
                doneNote := ""
                if (RegExMatch(rawJson, "i)\bDONE:[ \t]*(?:\R[ \t]*)?([^\r\n]+)", dnMatch))
                    doneNote := Trim(dnMatch1)
                ; no memory of old screenshots: an image-based coordinate click with no screenshot in this task is a guess, so force a fresh look
                if (g_VisEverUsed && !g_VisThisTask && !g_WebViewMode && API_KEY != "" && RegExMatch(doChain, "i)(^|\|\|)\s*((xy|dxy|rxy)\s|(click|dclick|rclick)\s+-?\d+[\s,]+-?\d)") && !RegExMatch(doChain, "i)RS")) {
                    g_VisRetryNote := "Your last chain was NOT run: you have no screenshot of the current screen (you do not remember earlier ones). Use the attached screenshot and its grid to give the coordinates again."
                    g_LastDoChain := ""
                    wantScreen := true
                    wantVision := true
                    outputOnly := false
                    continue
                }
                if (doChain = g_LastDoChain && g_PsBlock = g_LastPsBlock)
                    g_SameChainCount++
                else
                    g_SameChainCount := 0
                if (g_SameChainCount >= 2) {
                    g_Running := false
                    g_AgentState := "idle"
                    UI_HideCursor()
                    UI_RenderOrb()
                    UI_ShowToast(doneNote != "" ? doneNote : "Stopped, I was going in circles", 4000, "idle")
                    return
                }
                g_LastDoChain := doChain
                g_LastPsBlock := g_PsBlock
                g_PsOut := ""

                g_AgentState := "acting"
                g_ShowDots := true
                UI_RenderOrb()
                liveNote := Trim(RegExReplace(rawJson, "im)(DO:|DONE:|\bNEED_SCREEN\b)[^\r\n]*", ""))
                if (g_PsBlock != "")
                    liveNote := Trim(RegExReplace(liveNote, "i)\b(powershell|pwsh|ps1)\b", ""), " `t`r`n")
                if (liveNote != "")
                    UI_ShowToast(SubStr(liveNote, 1, 140), 0, "acting")
                wantRead := false
                sawScreen := false
                waitUser := false
                chainSplit := StrReplace(doChain, "||", "`n")
                Loop, Parse, chainSplit, `n, `r
                {
                    if (g_Abort)
                        break
                    stepCmd := Trim(A_LoopField)
                    if (stepCmd = "")
                        continue
                    if (RegExMatch(stepCmd, "i)^WAIT\b")) {
                        waitUser := true
                        break
                    }
                    safe := RegExMatch(stepCmd, "i)^(open|focus|scroll|hscroll|hover|sleep|getclip|RS|RSV)\b")
                    while (!safe && g_Partial && !g_Queue.Length() && !g_Abort)
                        Agent_Sleep(100)
                    if (g_Abort)
                        break
                    if ((!safe && g_Queue.Length()) || !Chat_Gate(stepCmd)) {
                        wantRead := true, sawScreen := true   ; new input or mouse moved: drop the rest, replan
                        g_LastDoChain := ""
                        break
                    }
                    if (RegExMatch(stepCmd, "i)^RSV\b")) {
                        wantRead := true
                        sawScreen := true
                        if (!g_WebViewMode && API_KEY != "")
                            wantVision := true
                        continue
                    }
                    if (RegExMatch(stepCmd, "i)^RS\b")) {
                        wantRead := true
                        sawScreen := true
                        continue
                    }
                    if (RegExMatch(stepCmd, "i)^(ps(\s|$)|getclip\b)"))
                        wantRead := true
                    if (g_PsVisible && RegExMatch(stepCmd, "i)^ps(\s|$)"))
                        sawScreen := true   ; the result is only on screen
                    Cursor_Retake()
                    Agent_ExecDoCmd(stepCmd)
                    if (InStr(g_PsOut, "Action failed:"))
                        wantRead := true   ; let the model see the error
                }
                Cursor_Release()
                if (g_Abort)
                    return
                cleanMsg := Trim(RegExReplace(rawJson, "im)(DO:|\bNEED_SCREEN\b)[^\r\n]*", ""))
                cleanMsg := Trim(RegExReplace(cleanMsg, "im)^\s*DONE:\s*", ""))
                if (g_PsBlock != "")
                    cleanMsg := Trim(RegExReplace(cleanMsg, "i)\b(powershell|pwsh|ps1)\b", ""), " `t`r`n")
                if (doneNote != "")
                    cleanMsg := doneNote
                if (plainDone && !InStr(g_PsOut, "Action failed:"))
                    wantRead := false, waitUser := false
                if (waitUser) {
                    g_AgentState := "idle"
                    UI_RenderOrb()
                    if (cleanMsg != "" && !g_Partial)
                        Board_Reply(cleanMsg, 0)   ; a real question, as a card
                    else
                        UI_HideToast()   ; plain WAIT is silent
                    while (!g_Queue.Length() && !g_Abort && g_CmdOpen && A_TickCount - g_KeyTick < 4000 && (g_Partial || Trim(SubStr(g_Buf, g_SentLen + 1)) != ""))
                        Agent_Sleep(100)
                    if (g_Abort)
                        return
                    if (!g_Queue.Length()) {
                        if (++waitNudges > 2) {   ; still waiting after two nudges: end instead of looping
                            g_Running := false
                            Board_Reply(cleanMsg != "" ? cleanMsg : "Done.", 5000)
                            return
                        }
                        g_Queue.Push("(The user stopped typing; nothing more is coming. Do not WAIT: continue now with your best interpretation.)")
                    }
                    g_LastDoChain := "", wantScreen := true, outputOnly := false
                    continue
                }
                if (!wantRead || g_StepCount >= maxSteps) {
                    g_Running := false
                    g_AgentState := "idle"
                    g_ShowDots := false
                    UI_HideCursor()
                    if (!g_StreamActive)
                        UI_HideToast()
                    UI_RenderOrb()
                    Board_Reply(cleanMsg != "" ? cleanMsg : "Done.", 5000)
                    return
                }
                ; Multi-step continuation: wait briefly for UI to settle, capture fresh diff, keep going!
                Sleep, 120
                wantScreen := true
                outputOnly := !sawScreen   ; ps/getclip only: send just the output, skip the screen
                continue
            }
            ; 3) Plain concise multi-line reply from Google AI Mode (keeps newlines!)
            g_Running := false
            g_AgentState := "idle"
            UI_HideCursor()
            UI_RenderOrb()
            cleanReply := Trim(RegExReplace(rawJson, "im)^\s*DONE:\s*", ""))
            if (g_PsBlock != "")
                cleanReply := Trim(RegExReplace(cleanReply, "i)\b(powershell|pwsh|ps1)\b", ""), " `t`r`n")
            if (StrLen(cleanReply) > 340)
                cleanReply := SubStr(cleanReply, 1, 337) . "..."
            Board_Reply(cleanReply, 8000)
            return
        }

        ; Concise talk-back to user
        reply := (cmd.reply != "") ? cmd.reply : cmd.thought
        if (reply != "")
            UI_ShowToast(reply, 0, "acting")

        ; If AI asked to inspect the screen before acting, capture next turn immediately
        if (cmd.need_screen = true || cmd.need_screen = 1) {
            wantScreen := true
            if (!IsObject(cmd.actions) || cmd.actions.Length() = 0)
                continue
        }

        ; Execute batched actions locally
        if (IsObject(cmd.actions) && cmd.actions.Length() > 0) {
            wantScreen := true
            g_AgentState := "acting"
            g_ShowDots := true
            UI_RenderOrb()
            prevSnap := g_PrevUITree
            for i, act in cmd.actions {
                if (g_Abort)
                    break
                Agent_ExecAction(act)
            }
            Sleep, 180
            afterUIA := UIA_CaptureTree(g_TargetHwnd, false)
            if (afterUIA.changed)
                g_NoChangeStreak := 0
            else
                g_NoChangeStreak++
        }

        if (cmd.done = true || cmd.done = 1) {
            g_Running := false
            g_AgentState := "idle"
            UI_RenderOrb()
            finalMsg := (reply != "") ? reply : "Done"
            Board_Reply(finalMsg, 5000)
            return
        }
    }

    if (!g_Abort)
        Agent_Stop("Completed max steps (" . g_StepCount . ")")
}

Agent_ExecAction(act) {
    global g_UIA_Map, g_Abort
    t := act.type

    ; Safety check on sensitive element names or typed messages
    targetName := ""
    if (act.id && g_UIA_Map.HasKey(act.id))
        targetName := g_UIA_Map[act.id].name
    checkStr := targetName . " " . act.text

    if (t = "click_id" && g_UIA_Map.HasKey(act.id)) {
        el := g_UIA_Map[act.id]
        UI_MoveCursorSmooth(el.cx, el.cy)
        cx := el.cx, cy := el.cy
        Click, %cx%, %cy%
    } else if (t = "double_click_id" && g_UIA_Map.HasKey(act.id)) {
        el := g_UIA_Map[act.id]
        UI_MoveCursorSmooth(el.cx, el.cy, 35, 2)
        cx := el.cx, cy := el.cy
        Click, %cx%, %cy%, 2
    } else if (t = "right_click_id" && g_UIA_Map.HasKey(act.id)) {
        el := g_UIA_Map[act.id]
        UI_MoveCursorSmooth(el.cx, el.cy)
        cx := el.cx, cy := el.cy
        Click, Right, %cx%, %cy%
    } else if (t = "click_xy") {
        ax := act.x + 0, ay := act.y + 0
        UI_MoveCursorSmooth(ax, ay)
        Click, %ax%, %ay%
    } else if (t = "type") {
        clipSaved := ClipboardAll
        Clipboard := act.text
        ClipWait, 1
        Send, ^v
        Sleep, 60
        if (act.enter)
            Send, {Enter}
        Sleep, 40
        Clipboard := clipSaved
    } else if (t = "key") {
        Send, % act.keys
    } else if (t = "scroll") {
        delta := (act.delta != "") ? (act.delta + 0) : -3
        Agent_Scroll(0x0800, (delta > 0) ? 1 : -1, Min(Abs(delta), 15), act.x, act.y)
    } else if (t = "sleep") {
        ms := (act.ms != "") ? (act.ms + 0) : 200
        if (ms > 3000)
            ms := 3000
        Sleep, %ms%
    }
}

; Delivers a wheel message directly to the window under the pointer (no LL hook, no injected input),
; so mouse-remapping tools that disable the wheel do not intercept it
Agent_WheelAt(msg, delta) {
    MouseGetPos, x, y
    x := Round(x), y := Round(y)
    VarSetCapacity(pt, 8, 0)
    NumPut(x, pt, 0, "Int"), NumPut(y, pt, 4, "Int")
    hw := DllCall("WindowFromPoint", "Int64", NumGet(pt, 0, "Int64"), "Ptr")
    if (!hw)
        return
    wp := (delta & 0xFFFF) << 16
    lp := ((y & 0xFFFF) << 16) | (x & 0xFFFF)
    DllCall("PostMessage", "Ptr", hw, "UInt", msg, "UPtr", wp, "UPtr", lp)
}

; Real wheel at a pane (vertical 0x0800 / horizontal 0x1000): moves the real pointer there first
Agent_Scroll(flag, sign, ticks, sx := "", sy := "") {
    global g_Abort, g_ExpMouseX, g_ExpMouseY
    if (sx != "" && sy != "") {
        UI_MoveCursorSmooth(sx + 0, sy + 0, 35, false)
        MouseMove, % sx + 0, % sy + 0, 0
        g_ExpMouseX := sx + 0, g_ExpMouseY := sy + 0
    } else {
        MouseGetPos, px, py
        UI_MoveCursorSmooth(px, py, 35, false)
        g_ExpMouseX := px, g_ExpMouseY := py
    }
    Loop, %ticks% {
        if (g_Abort)
            return
        Agent_WheelAt((flag = 0x1000) ? 0x020E : 0x020A, sign * 120)
        Sleep, 40
    }
    Agent_Sleep(120)
}

Agent_Stop(msg := "Stopped", noToast := false) {
    global g_Running, g_Abort, g_AgentState
    global g_Queue, g_Partial, g_PartialInFlight
    g_Queue := [], g_Partial := false, g_PartialInFlight := false
    g_Abort := true
    g_Running := false
    g_AgentState := "idle"
    UI_HideCursor()
    UI_RenderOrb()
    if (noToast)
        UI_HideToast()   ; stop button: remove the Working capsule too
    else
        UI_ShowToast(msg, 3000, "idle")
}

; Resolve "&lt;id&gt;" (element number) or "&lt;x&gt;,&lt;y&gt;" (screen coords) to screen x/y
Agent_ResolvePt(tok, ByRef px, ByRef py) {
    global g_UIA_Map
    tok := Trim(tok)
    if (RegExMatch(tok, "^(\d+)\s*,\s*(\d+)$", mm)) {
        px := mm1 + 0, py := mm2 + 0
        return true
    }
    if (RegExMatch(tok, "^\d+$") && g_UIA_Map.HasKey(tok + 0)) {
        el := g_UIA_Map[tok + 0]
        px := el.cx, py := el.cy
        return true
    }
    return false
}

Agent_Drag(x1, y1, x2, y2) {
    global g_Abort, g_DragBusy, g_CursorX, g_CursorY, FAST_MODE, g_ExpMouseX, g_ExpMouseY
    g_DragBusy := true
    UI_MoveCursorSmooth(x1, y1, FAST_MODE ? 0 : 12, false)
    MouseMove, %x1%, %y1%, 0
    g_ExpMouseX := x1, g_ExpMouseY := y1
    Click, %x1%, %y1%, Down
    steps := FAST_MODE ? 2 : 4
    Loop, %steps% {
        if (g_Abort)
            break
        t := A_Index / steps
        e := t * t * (3 - 2 * t)
        cx := Round(x1 + (x2 - x1) * e)
        cy := Round(y1 + (y2 - y1) * e)
        MouseMove, %cx%, %cy%, 0
        g_ExpMouseX := cx, g_ExpMouseY := cy
        g_CursorX := cx, g_CursorY := cy
        UI_RenderCursor(false)
        if (!FAST_MODE)
            Sleep, 2
    }
    MouseMove, %x2%, %y2%, 0
    g_ExpMouseX := x2, g_ExpMouseY := y2
    g_CursorX := x2, g_CursorY := y2
    UI_RenderCursor(false)
    Click, %x2%, %y2%, Up
    g_DragBusy := false
}

Explorer_GetPath(hwnd) {
    ; Folder shown in an open File Explorer window (empty when hwnd is not one)
    static shell := 0
    if (!hwnd)
        return ""
    WinGetClass, cls, ahk_id %hwnd%
    if (cls != "CabinetWClass")
        return ""
    try {
        if (!shell)
            shell := ComObjCreate("Shell.Application")   ; created once, reused every step
        for w in shell.Windows {
            if (w.HWND = hwnd)
                return w.Document.Folder.Self.Path
        }
    }
    return ""
}

; Wrapper: normalizes odd whitespace, extracts, then scrubs any language-label leftovers so they never reach a toast.
Agent_ExtractCodeBlock(ByRef txt) {
    txt := StrReplace(txt, Chr(160), " ")
    for i, zc in [8203, 8204, 8205, 65279]
        txt := StrReplace(txt, Chr(zc), "")
    bt := Chr(96)
    fence := bt . bt . bt
    ; unclosed fence: close it so the core extractor can match
    if (RegExMatch(txt, fence) && !RegExMatch(txt, "s)" . fence . "[^\r\n]*\R.*?\R[ \t]*" . fence))
        txt .= "`n" . fence
    code := Agent_ExtractCodeBlockCore(txt)
    txt := RegExReplace(txt, "im)^[\W_]*(?:powershell|pwsh|ps1|ps)\b(?:[\W_]*(?:copy|code|edit|run)\b)*[\W_]*$", "")
    txt := RegExReplace(txt, "im)^[\W_]*(?:(?:copy|code|edit)\b[\W_]*)+$", "")
    if (code != "")
        txt := RegExReplace(txt, "im)(?<=\S)(?:powershell|pwsh)[ \t]*$", "")
    txt := Trim(txt, " `t`r`n")
    return code
}

; Pulls the first fenced code block out of the reply (returns its exact text) and removes it, plus any language label line, from txt.
Agent_ExtractCodeBlockCore(ByRef txt) {
    bt := Chr(96)
    fence := bt . bt . bt
    if (RegExMatch(txt, "s)" . fence . "[^\r\n]*\R(.*?)\R[ \t]*" . fence, bm)) {
        code := bm1
        txt := StrReplace(txt, bm, "", cnt, 1)
        txt := RegExReplace(txt, "im)^[ \t]*(powershell|pwsh|ps1|shell|bash|text|plaintext|cmd|batch)(?:[ \t]+(?:copy(?: code)?|edit|run))*[ \t]*(\R|$)", "")
        return code
    }
    ; Fallback: the page text has no fences (code widget) -> a language label line, then the code to the end of the reply
    lp := RegExMatch(txt, "is)(?:^|\R)[ \t]*(?:powershell|pwsh|ps1)(?:[ \t]+(?:copy(?: code)?|edit|run))*[ \t]*\R(?:[ \t]*(?:copy(?: code)?|edit|run)[ \t]*\R)?(.*)$", lm)
    if (!lp)
        return ""
    code := lm1
    txt := SubStr(txt, 1, lp - 1)
    ; trailing prose lines (a closing remark such as "Building your racing game") are not code: move them back to the reply
    Loop, 3 {
        if (!RegExMatch(code, "s)^(.*)\R([^\r\n]*)\s*$", tl))
            break
        last := Trim(tl2)
        if (last = "" || RegExMatch(last, "[\$;{}()=<>'""|\\/@\[\]&*%+-]"))
            break
        code := tl1
        txt .= "`n" . last
    }
    return RTrim(code, " `t`r`n")
}

; Starts a process with CREATE_NO_WINDOW + SW_HIDE, so no console window appears even for an instant.
; AHK's Run with Hide still flashes the console of powershell.exe on the first start.
Proc_RunHidden(cmd) {
    pSize := A_PtrSize
    siSize := (pSize = 8) ? 104 : 68
    VarSetCapacity(si, siSize, 0)
    NumPut(siSize, si, 0, "UInt")
    NumPut(0x1, si, (pSize = 8) ? 60 : 40, "UInt")        ; STARTF_USESHOWWINDOW
    NumPut(0, si, (pSize = 8) ? 62 : 44, "UShort")        ; SW_HIDE
    VarSetCapacity(pi, (pSize = 8) ? 24 : 16, 0)
    ok := DllCall("CreateProcessW", "Ptr", 0, "WStr", cmd, "Ptr", 0, "Ptr", 0, "Int", 0
        , "UInt", 0x08000000, "Ptr", 0, "Ptr", 0, "Ptr", &si, "Ptr", &pi)   ; CREATE_NO_WINDOW
    if (!ok)
        return 0
    pid := NumGet(pi, 2 * pSize, "UInt")
    DllCall("CloseHandle", "Ptr", NumGet(pi, 0, "Ptr"))
    DllCall("CloseHandle", "Ptr", NumGet(pi, pSize, "Ptr"))
    return pid
}

PS_EnsureServer() {
    global PS_PID
    if (PS_PID) {
        Process, Exist, %PS_PID%
        if (ErrorLevel)
            return
    }
    ; fresh worker: clear any leftovers from a previous one
    FileDelete, %A_Temp%\skydive_ps.req
    FileDelete, %A_Temp%\skydive_ps.req.tmp
    FileDelete, %A_Temp%\skydive_ps.out
    FileDelete, %A_Temp%\skydive_ps.done
    ps =
(
$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$sk_tmp = [IO.Path]::GetTempPath()
$sk_req = Join-Path $sk_tmp 'skydive_ps.req'
$sk_out = Join-Path $sk_tmp 'skydive_ps.out'
$sk_done = Join-Path $sk_tmp 'skydive_ps.done'
$sk_enc = New-Object Text.UTF8Encoding($false)
while ($true) {
 if (Test-Path -LiteralPath $sk_req) {
  $sk_code = [IO.File]::ReadAllText($sk_req, [Text.Encoding]::UTF8)
  Remove-Item -LiteralPath $sk_req -Force -ErrorAction SilentlyContinue
  try { $sk_res = (Invoke-Expression $sk_code *>&1 | Out-String) } catch { $sk_res = ($_ | Out-String) }
  [IO.File]::WriteAllText($sk_out, [string]$sk_res, $sk_enc)
  [IO.File]::WriteAllText($sk_done, '1', $sk_enc)
 }
 Start-Sleep -Milliseconds 8
}
)
    srv := A_Temp . "\skydive_pssrv.ps1"
    FileDelete, %srv%
    FileAppend, %ps%, %srv%, UTF-8
    PS_PID := Proc_RunHidden("powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ . srv . """")
}

; Visible mode: paste the command into an on-screen PowerShell window. The model reads the result from the screen.
Agent_RunPSVisible(psCmd) {
    global g_PsOut, g_Abort, g_TargetHwnd, g_FocusGraceUntil
    title := "Skydive PowerShell"
    g_FocusGraceUntil := A_TickCount + 10000
    SetTitleMatchMode, 2
    if (!WinExist(title)) {
        Run, powershell.exe -NoExit -NoProfile -Command "$Host.UI.RawUI.WindowTitle='%title%'",, UseErrorLevel
        WinWait, %title%,, 8
    }
    WinActivate, %title%
    WinWaitActive, %title%,, 3
    if (ErrorLevel) {
        Agent_Fail("could not focus the PowerShell window")
        return
    }
    g_TargetHwnd := WinExist("A")
    Agent_Sleep(500)
    if (g_Abort)
        return
    clipSaved := ClipboardAll
    Clipboard := ""
    Clipboard := psCmd
    ClipWait, 1
    ; never paste or press Enter into another window
    if (!ErrorLevel && WinActive(title)) {
        Send, ^v
        Sleep, 200
        if (WinActive(title)) {
            Send, {Enter}
            if (InStr(psCmd, "`n"))
                Send, {Enter}   ; closes a pasted multi-line block
            g_PsOut .= "PS> typed in the visible PowerShell window: read the result on screen`n"
        }
    } else
        Agent_Fail("could not paste into PowerShell")
    Sleep, 150
    Clipboard := clipSaved
    Agent_Sleep(1000)
}

; Visible mode: open like a person does. App names go through Start search; paths, URLs and arguments through Win+R.
Agent_OpenVisible(target) {
    useStart := RegExMatch(target, "^[\w +-]+$")
    if (useStart)
        Send, {LWin}
    else
        Send, #r
    ok := false
    Loop, 40 {
        Sleep, 50
        WinGet, exe, ProcessName, A
        WinGetClass, cls, A
        if (useStart ? RegExMatch(exe, "i)^(SearchHost|SearchApp|StartMenuExperienceHost)\.exe$") : cls = "#32770") {
            ok := true
            break
        }
    }
    if (!ok) {
        Agent_Fail((useStart ? "Start menu" : "Run dialog") . " did not appear, nothing typed")
        return false
    }
    Sleep, 300
    SendRaw, %target%
    Sleep, % useStart ? 700 : 200   ; let the search results settle
    Send, {Enter}
    Sleep, 400
    return true
}

; Visible Execution: the AI launches things itself with keys, so no rule or example may show "open".
Visible_Rules(t) {
    if (!InStr(t, "DO:"))
        return t
    t := StrReplace(t, "open <app_or_url>, focus", "focus")
    t := RegExReplace(t, "(DO: |\|\| )open (?!<)([^\s|]*[:\\./][^\s|]*)", "$1key WIN+R || type $2 || key Enter")
    t := RegExReplace(t, "(DO: |\|\| )open ([^\s|]+)", "$1key WIN || type $2 || key Enter")
    return t . "`nVISIBLE EXECUTION (OVERRIDE): never write the open command. Launch like a person: apps with key WIN || type <name> || key Enter; websites, files and settings pages with key WIN+R || type <address> || key Enter. These steps already wait for each window, so add no sleep.`n"
}

; Rewrites the ps instructions and examples for visible mode (API and webview).
PsVisible_Rules(t) {
    t := RegExReplace(t, "`am)^ps <one-liner>.*$", "ps <one-liner>  (bare, not quoted). Types the command into a VISIBLE PowerShell window and presses Enter. Output is NOT returned as text: end the chain with RS and read it on the screen. If it is still running, use DO: sleep 3000 || RS. ps ALONE pastes the ONE fenced code block in your reply (long or multi-line code, writing files with @' ... '@ here-strings).")
    t := RegExReplace(t, "`am)^save a note and open it ->.*$", "save a note and open it -> DO: ps || open C:\Users\me\note.txt || RS   (plus one code block: Set-Content -Path C:\Users\me\note.txt -Value 'hello')")
    t := RegExReplace(t, "`am)^free disk space ->.*$", "free disk space -> DO: ps Get-PSDrive C || RS   then, after reading the window: DONE: C: has 120 GB free")
    t := StrReplace(t, "A ps or getclip chain without it returns only the output.", "A getclip chain without it returns only the output. A ps chain always needs RS to read the result.")
    return t
}

; Runs one PowerShell command in the persistent worker (no cold process start per command).
Agent_RunPS(psCmd) {
    global g_PsOut, g_Abort, PS_PID, g_PsVisible
    if (g_PsVisible)
        return   ; visible mode: the hidden shell is never used for the model
    PS_EnsureServer()
    req := A_Temp . "\skydive_ps.req"
    reqTmp := req . ".tmp"
    outf := A_Temp . "\skydive_ps.out"
    done := A_Temp . "\skydive_ps.done"
    FileDelete, %done%
    FileDelete, %outf%
    FileDelete, %reqTmp%
    FileAppend, %psCmd%, %reqTmp%, UTF-8
    FileMove, %reqTmp%, %req%, 1
    t0 := A_TickCount, iter := 0, timedOut := false
    Loop {
        if (FileExist(done))
            break
        if (g_Abort || A_TickCount - t0 > 30000) {
            timedOut := true
            break
        }
        iter++
        if (Mod(iter, 4) = 0)
            UI_PumpTick()
        Sleep, 10
    }
    out := ""
    if (timedOut) {
        Run, %ComSpec% /c taskkill /F /T /PID %PS_PID%,, Hide   ; next call starts a fresh worker
        PS_PID := 0
    } else
        FileRead, out, *P65001 %outf%
    FileDelete, %done%
    FileDelete, %outf%
    out := Trim(out, " `t`r`n")
    nLines := StrLen(psCmd) - StrLen(StrReplace(psCmd, "`n")) + 1
    lbl := (nLines > 1) ? SubStr(RegExReplace(psCmd, "s)\R.*$", ""), 1, 120) . " ... (script, " . nLines . " lines)" : SubStr(psCmd, 1, 200)
    if (timedOut && out = "")
        out := g_Abort ? "(stopped)" : "(timed out)"
    g_PsOut .= "PS> " . lbl . "`n" . (out != "" ? out : "(no output)") . "`n"
}

; The model sometimes puts real line breaks inside "type": rejoin the DO chain (up to its last "||") into one line.
Agent_JoinDoLines(txt) {
    if (!RegExMatch(txt, "is)^(.*?DO:[ \t]*)(.*\|\|[^\r\n]*)(.*)$", m))
        return txt
    if (RegExMatch(m2, "im)^\s*(DO|DONE):"))
        return txt
    chain := RegExReplace(m2, "\s*\|\|\s*", " || ")   ; breaks around separators are just spacing
    chain := RegExReplace(chain, "\r?\n", "\n")        ; breaks inside text become a literal \n for type
    return m1 . chain . m3
}

; True when screen point (x,y) lies inside the target window (always true when there is no target)
Agent_InTarget(x, y) {
    global g_TargetHwnd
    if (!g_TargetHwnd || !WinExist("ahk_id " . g_TargetHwnd))
        return true
    WinGetPos, wx, wy, ww, wh, ahk_id %g_TargetHwnd%
    return (x >= wx && x < wx + ww && y >= wy && y < wy + wh)
}

Label_Norm(t) {
    StringLower, t, t
    return Trim(RegExReplace(t, "[^\p{L}\p{N}]+", " "))
}

; 0-100 similarity of a wanted label to a candidate
Label_Score(want, have) {
    if (Trim(want) = Trim(have) && Trim(want) != "")   ; also covers symbol labels like + or x
        return 100
    a := Label_Norm(want), b := Label_Norm(have)
    if (a = "" || b = "")
        return 0
    if (a == b)
        return 100
    if InStr(" " . b . " ", " " . a . " ")
        return 90 - Min(20, (StrLen(b) - StrLen(a)) // 4)
    if (StrLen(a) >= 3 && InStr(b, a))
        return 70
    a2 := StrReplace(a, " "), b2 := StrReplace(b, " ")
    n := StrLen(a2) - 1, m := StrLen(b2) - 1, hit := 0
    if (n < 1 || m < 1)
        return 0
    Loop, %n%
        if (pos := InStr(b2, SubStr(a2, A_Index, 2)))
            hit++, b2 := SubStr(b2, 1, pos - 1) . "#" . SubStr(b2, pos + 1)
    return Round(200 * hit / (n + m))
}


; Fresh UIA scan (then OCR if no strong match), retried while a new window is still loading.
; click 'label': scans when the command runs. Exact labels win; a strong fuzzy match is accepted only after waiting for an exact one.
Agent_ClickLabel(verb, label, hx := "", hy := "") {
    global g_UIA_Map, g_TargetHwnd, g_Abort, g_MoveOmega
    StringLower, verb, verb
    saved := g_UIA_Map, start := A_TickCount
    Loop {
        hwnd := g_TargetHwnd
        if (!hwnd || !WinExist("ahk_id " . hwnd))
            hwnd := WinExist("A")
        tree := UIA_ReadRaw(hwnd)
        hits := [], top := 0
        for id, el in tree.map
            Label_Consider(hits, top, Max(Label_Score(label, el.name), Label_Score(label, el.val)), el.cx, el.cy)
        if (top < 100) {
            ocr := OCR_CaptureWindowRegions(hwnd, tree.map)
            Loop, Parse, ocr, `n, `r
                if (RegExMatch(Trim(A_LoopField), "^(.*)@(-?\d+),(-?\d+)$", o))
                    Label_Consider(hits, top, Label_Score(label, o1), o2 + 0, o3 + 0)
        }
        if (top = 100 || g_Abort || A_TickCount - start > 3000)
            break
        Agent_Sleep(100)
    }
    g_UIA_Map := saved
    if (g_Abort)
        return
    ; keep the best-scoring points; with an @x,y hint keep only the nearest of them
    best := [], near := ""
    for i, h in hits {
        if (h.score < top - 2)
            continue
        if (hx = "")
            best.Push(h)
        else {
            d := (h.x - hx) ** 2 + (h.y - hy) ** 2
            if (near = "" || d < near)
                near := d, best := [h]
        }
    }
    if (best.Length() != 1) {
        Agent_Fail((best.Length() ? "several targets match" : "no target matches") . " '" . label . "', nothing done")
        return
    }
    x := best[1].x, y := best[1].y
    g_MoveOmega := 60
    if (verb = "hover")
        Agent_ExecDoCmdInner("hover " . x . "," . y)
    else
        Agent_ExecDoCmdInner((verb = "click" ? "xy " : verb = "dclick" ? "dxy " : "rxy ") . x . " " . y)
    g_MoveOmega := 34
}

; collects matches of 70+; the same control listed twice (button and its text) counts once
Label_Consider(hits, ByRef top, score, x, y) {
    if (score < 70)
        return
    top := Max(top, score)
    for i, h in hits
        if (Abs(h.x - x) < 12 && Abs(h.y - y) < 12) {
            h.score := Max(h.score, score)
            return
        }
    hits.Push({score: score, x: x, y: y})
}

; True while the Start menu / search or the Run dialog has focus.
Agent_InLauncher() {
    WinGet, exe, ProcessName, A
    WinGetClass, cls, A
    return RegExMatch(exe, "i)^(SearchHost|SearchApp|StartMenuExperienceHost)\.exe$") || (cls = "#32770" && exe = "explorer.exe")
}

Agent_ExecDoCmd(cmdStr) {
    global g_Running
    if (!RegExMatch(cmdStr, "i)^(click|dclick|rclick|mclick|xy|dxy|rxy|drag|hover|scroll|hscroll)\b")) {
        Agent_ExecDoCmdInner(cmdStr)
        return
    }
    Agent_ExecDoCmdInner(cmdStr)
}

Agent_ExecDoCmdInner(cmdStr) {
    global g_UIA_Map, g_Abort, g_ExpMouseX, g_ExpMouseY, g_PsOut, g_PsBlock, g_TargetHwnd, hOrb, hToast, hCmd, hCmdBg, g_PsVisible, g_FocusGraceUntil
    if (g_Abort)
        return
    cmdStr := RegExReplace(cmdStr, "i)^(hover|move)\s+(-?\d+)\s+(-?\d+)\s*$", "$1 $2,$3")   ; "hover 960 540" is a point too
    if (RegExMatch(cmdStr, "i)^(click|dclick|rclick|hover)\s+([""'])(.+)\2(?:\s*@\s*(-?\d+)\s*,\s*(-?\d+))?\s*$", q)) {
        Agent_ClickLabel(q1, q3, q4, q5)
        return
    }
    ; "click 300,400" means coordinates, not element 300
    if (RegExMatch(cmdStr, "i)^(click|dclick|rclick)\s+(\d+)(?:\s*,\s*|\s+)(\d+)\s*$", c))
        cmdStr := (c1 = "click" ? "xy" : c1 = "dclick" ? "dxy" : "rxy") . " " . c2 . " " . c3
    else if (RegExMatch(cmdStr, "i)^(click|dclick|rclick)\s+(\d+)", c) && !g_UIA_Map.HasKey(c2 + 0)) {
        Agent_Fail("no element " . c2 . " on screen")
        return
    }
    ; a click outside the target window would focus another window (and lose a game's focus): refuse it
    if (RegExMatch(cmdStr, "i)^(xy|dxy|rxy)\s+(-?\d+)[\s,]+(-?\d+)", gm)) {
        if (!Agent_InTarget(gm2, gm3)) {
            g_PsOut .= "PS> point " . gm2 . "," . gm3 . " is outside the target window: not clicked`n"
            return
        }
    } else if (RegExMatch(cmdStr, "i)^drag\s+(\d+)\s*,\s*(\d+)\s+(\d+)\s*,\s*(\d+)", gm)) {
        if (!Agent_InTarget(gm1, gm2) || !Agent_InTarget(gm3, gm4)) {
            g_PsOut .= "PS> drag point is outside the target window: not dragged`n"
            return
        }
    }
    if (RegExMatch(cmdStr, "i)^dclick\s+(\d+)", m)) {
        id := m1 + 0
        if (g_UIA_Map.HasKey(id)) {
            el := g_UIA_Map[id]
            UI_MoveCursorSmooth(el.cx, el.cy, 35, 2)
            cx := el.cx, cy := el.cy
            Click, %cx%, %cy%, 2
            Sleep, 160
        }
    } else if (RegExMatch(cmdStr, "i)^rclick\s+(\d+)", m)) {
        id := m1 + 0
        if (g_UIA_Map.HasKey(id)) {
            el := g_UIA_Map[id]
            UI_MoveCursorSmooth(el.cx, el.cy)
            cx := el.cx, cy := el.cy
            Click, Right, %cx%, %cy%
            Sleep, 50
        }
    } else if (RegExMatch(cmdStr, "i)^click\s+(\d+)", m)) {
        id := m1 + 0
        if (g_UIA_Map.HasKey(id)) {
            el := g_UIA_Map[id]
            UI_MoveCursorSmooth(el.cx, el.cy)
            cx := el.cx, cy := el.cy
            Click, %cx%, %cy%
            Agent_Sleep(50)
        }
    } else if (RegExMatch(cmdStr, "i)^xy\s+(-?\d+)[\s,]+(-?\d+)", m)) {
        ax := m1 + 0, ay := m2 + 0
        DebugLog("XY raw=" . cmdStr . " -> " . ax . "," . ay . " (vis=" . g_VisSX . "," . g_VisSY . " " . g_VisSW . "x" . g_VisSH . " / " . g_VisDW . "x" . g_VisDH . ")")
        UI_MoveCursorSmooth(ax, ay)
        Click, %ax%, %ay%
        g_ExpMouseX := ax, g_ExpMouseY := ay
        Agent_Sleep(50)
    } else if (RegExMatch(cmdStr, "i)^scroll\s+(up|down)(?:\s+(\d+))?(?:\s+at\s+(-?\d+)[\s,]+(-?\d+))?", m)) {
        ticks := (m2 != "") ? Min(m2 + 0, 15) : 4
        Agent_Scroll(0x0800, (m1 = "up") ? 1 : -1, ticks, m3, m4)
    } else if (RegExMatch(cmdStr, "i)^type\s+(.+)", m)) {
        clipSaved := ClipboardAll
        txtToType := StrReplace(StrReplace(StrReplace(Trim(m1), "\r\n", "\n"), "\n", "`r`n"), "\t", "`t")   ; "\r\n" counts as one line break
        Clipboard := txtToType
        ClipWait, 1
        Send, ^v
        Agent_Sleep(300)
        Clipboard := clipSaved
    } else if (RegExMatch(cmdStr, "i)^look\s+(-?\d+)\s+(-?\d+)$", m)) {
        ; instant relative mouse turn for 3D games: one move event, no intermediate steps
        Gui, Cursor:Hide   ; hide during a camera turn; real mouse stays locked
        g_CursorVisible := false
        DllCall("mouse_event", "UInt", 0x0001, "Int", m1 + 0, "Int", m2 + 0, "Int", 0, "UPtr", 0)   ; MOUSEEVENTF_MOVE
        MouseGetPos, g_ExpMouseX, g_ExpMouseY
        Sleep, 30
    } else if (RegExMatch(cmdStr, "i)^hold\s+(\S+)(?:\s+(\d+))?$", m) && InStr(m1, "+")) {
        ; hold SEVERAL keys at once: hold w+shift 400  /  hold ctrl+a 300 (all down together, all released together)
        ms := (m2 != "") ? m2 + 0 : 400
        ms := Min(4000, Max(50, ms))
        downList := []
        Loop, Parse, m1, +
        {
            k := Trim(A_LoopField)
            if (k = "")
                continue
            name := ""
            if (RegExMatch(k, "^[A-Za-z0-9]$"))
                name := k
            else {
                StringLower, kl, k
                if (kl = "space")
                    name := "Space"
                else if (kl = "shift")
                    name := "LShift"
                else if (kl = "ctrl" || kl = "control")
                    name := "LControl"
                else if (kl = "alt")
                    name := "LAlt"
                else if (kl = "win")
                    name := "LWin"
                else if (RegExMatch(kl, "^(up|down|left|right|enter|tab|esc|delete|backspace|home|end|pgup|pgdn|insert|f([1-9]|1[0-2]))$"))
                    name := kl
            }
            if (name != "")
                downList.Push(name)
            else
                Agent_Fail("hold: unsupported key " . k)
        }
        if (downList.MaxIndex() != "") {
            Loop, % downList.MaxIndex()
            {
                kd := downList[A_Index] . " down"
                Send, {%kd%}
            }
            t0 := A_TickCount
            while (!g_Abort && A_TickCount - t0 < ms)
                Sleep, 30
            Loop, % downList.MaxIndex()
            {
                ku := downList[A_Index] . " up"
                Send, {%ku%}   ; always release everything, even on abort
            }
        }
    } else if (RegExMatch(cmdStr, "i)^hold\s+(\S+)(?:\s+(\d+))?$", m)) {
        ; hold a key down for N ms (games ignore 0ms taps); F12/Esc aborts and the key is always released
        hk := m1
        if (RegExMatch(hk, "i)^space$"))
            hk := "{Space}"
        else if (RegExMatch(hk, "i)^shift$"))
            hk := "{LShift}"
        else if (RegExMatch(hk, "i)^(ctrl|control)$"))
            hk := "{LControl}"
        else if (RegExMatch(hk, "i)^alt$"))
            hk := "{LAlt}"
        else if (RegExMatch(hk, "i)^(up|down|left|right|enter|tab|esc|delete|backspace|home|end|pgup|pgdn|insert|f([1-9]|1[0-2]))$"))
            hk := "{" . hk . "}"
        if (RegExMatch(hk, "^[A-Za-z0-9]$"))
            keyTok := hk
        else if (RegExMatch(hk, "^\{[A-Za-z0-9]+\}$"))
            keyTok := SubStr(hk, 2, StrLen(hk) - 2)
        else
            keyTok := ""
        if (keyTok != "") {
            ms := (m2 != "") ? m2 + 0 : 400
            ms := Min(4000, Max(50, ms))
            Send, {%keyTok% down}
            t0 := A_TickCount
            while (!g_Abort && A_TickCount - t0 < ms)
                Sleep, 30
            Send, {%keyTok% up}   ; always release, even on abort
        } else
            Agent_Fail("hold: unsupported key " . m1)
    } else if (RegExMatch(cmdStr, "i)^(key|enter|press)\b\s*(.*)$", m)) {
        keys := Trim(m2)
        keys := Agent_NormalizeLiteralKeyCombos(keys)
        keys := RegExReplace(keys, "i)\bctrl\s*\+\s*", "^")
        keys := RegExReplace(keys, "i)\balt\s*\+\s*", "!")
        keys := RegExReplace(keys, "i)\bshift\s*\+\s*", "+")
        keys := RegExReplace(keys, "i)\bwin\s*\+\s*", "#")
        keys := RegExReplace(keys, "i)\{AltDown\}\s*(\{[^}]+\})\s*\{AltUp\}", "!$1")
        keys := RegExReplace(keys, "i)\{CtrlDown\}\s*(\{[^}]+\})\s*\{CtrlUp\}", "^$1")
        keys := RegExReplace(keys, "i)\{ShiftDown\}\s*(\{[^}]+\})\s*\{ShiftUp\}", "+$1")
        if (keys = "" && m1 = "enter")
            keys := "enter"
        if (keys = "" && g_PsVisible && Agent_InLauncher())
            keys := "enter"   ; a bare "key" in Start or Run can only mean launch
        keys := Agent_NormalizeKeys(keys)
        if (keys = "") {
            Agent_Fail("unrecognized key, nothing pressed: " . cmdStr)
            return
        }
        if (keys = "!{F4}")
            g_FocusGraceUntil := A_TickCount + 2000
        if (keys = "!{F4}" && g_TargetHwnd && WinExist("ahk_id " . g_TargetHwnd)) {
            WinActivate, ahk_id %g_TargetHwnd%
            WinWaitActive, ahk_id %g_TargetHwnd%,, 0.5
        }
        SetKeyDelay, 15, 25   ; brief down/up hold so apps and games that poll key state register the press
        opener := g_PsVisible && (keys = "{LWin}" || keys = "#{r}")
        launch := g_PsVisible && keys = "{Enter}" && Agent_InLauncher()
        if (opener || launch)
            g_FocusGraceUntil := A_TickCount + 5000
        prevWin := WinExist("A")
        Send, %keys%
        Sleep, 50
        t0 := A_TickCount
        while ((opener || launch) && !g_Abort && A_TickCount - t0 < 4000) {
            act := WinExist("A")
            inLauncher := Agent_InLauncher()
            if (act && act != prevWin && !Skydive_IsOwn(act) && (opener ? inLauncher : !inLauncher)) {
                g_TargetHwnd := act
                Sleep, 300   ; let it take keyboard input
                break
            }
            Sleep, 50
        }
    } else if (RegExMatch(cmdStr, "i)^open\s+(.+)", m)) {
        target := Trim(m1)
        g_FocusGraceUntil := A_TickCount + 5000
        prevWin := WinExist("A"), opened := true
        if (g_PsVisible)
            opened := Agent_OpenVisible(target)
        else
            try
                Run, %target%
            catch {
                opened := false
                Agent_Fail("could not open " . target)
            }
        ; wait (max 4s) for the new window, so later steps in the same chain land in it
        t0 := A_TickCount
        while (opened && !g_Abort && A_TickCount - t0 < 4000) {
            act := WinExist("A")
            if (act && act != prevWin && !Skydive_IsOwn(act)) {
                g_TargetHwnd := act
                break
            }
            Sleep, 50
        }
        Sleep, 500
    } else if (RegExMatch(cmdStr, "i)^drag\s+(\S+)\s+(?:to\s+)?(\S+)", m)) {
        if (Agent_ResolvePt(m1, x1, y1) && Agent_ResolvePt(m2, x2, y2))
            Agent_Drag(x1, y1, x2, y2)
        else
            Agent_Fail("bad drag points: " . cmdStr)
    } else if (RegExMatch(cmdStr, "i)^(hover|move)\s+(\S+)", m)) {
        if (Agent_ResolvePt(m2, hx, hy)) {
            UI_MoveCursorSmooth(hx, hy, 35, false)
            MouseMove, %hx%, %hy%, 0
            g_ExpMouseX := hx, g_ExpMouseY := hy
            Sleep, 120
        } else
            Agent_Fail("bad point: " . cmdStr)
    } else if (RegExMatch(cmdStr, "i)^mclick\s+(\S+)", m)) {
        if (Agent_ResolvePt(m1, hx, hy)) {
            UI_MoveCursorSmooth(hx, hy)
            Click, Middle, %hx%, %hy%
            g_ExpMouseX := hx, g_ExpMouseY := hy
            Sleep, 80
        } else
            Agent_Fail("bad point: " . cmdStr)
    } else if (RegExMatch(cmdStr, "i)^dxy\s+(-?\d+)[\s,]+(-?\d+)", m)) {
        ax := m1 + 0, ay := m2 + 0
        UI_MoveCursorSmooth(ax, ay, 35, 2)
        Click, %ax%, %ay%, 2
        g_ExpMouseX := ax, g_ExpMouseY := ay
        Sleep, 120
    } else if (RegExMatch(cmdStr, "i)^rxy\s+(-?\d+)[\s,]+(-?\d+)", m)) {
        ax := m1 + 0, ay := m2 + 0
        UI_MoveCursorSmooth(ax, ay)
        Click, Right, %ax%, %ay%
        g_ExpMouseX := ax, g_ExpMouseY := ay
        Sleep, 80
    } else if (RegExMatch(cmdStr, "i)^hscroll\s+(left|right)(?:\s+(\d+))?(?:\s+at\s+(-?\d+)[\s,]+(-?\d+))?", m)) {
        ticks := (m2 != "") ? Min(m2 + 0, 15) : 4
        Agent_Scroll(0x1000, (m1 = "right") ? 1 : -1, ticks, m3, m4)
    } else if (RegExMatch(cmdStr, "i)^focus\s+(.+)", m)) {
        ft := Trim(m1)
        SetTitleMatchMode, 2
        fh := WinExist(ft)
        if (fh && fh != hOrb && fh != hToast && fh != hCmd && fh != hCmdBg) {
            WinGet, mm, MinMax, ahk_id %fh%
            if (mm = -1)
                WinRestore, ahk_id %fh%
            g_FocusGraceUntil := A_TickCount + 2000
            WinActivate, ahk_id %fh%
            WinWaitActive, ahk_id %fh%,, 2
            g_TargetHwnd := fh
        } else
            Agent_Fail("no window titled " . ft)
        Sleep, 150
    } else if (RegExMatch(cmdStr, "i)^getclip\b")) {
        g_PsOut .= "CLIPBOARD:`n" . (Clipboard != "" ? Clipboard : "(empty)") . "`n"
    } else if (RegExMatch(cmdStr, "i)^ps(\s+(.+))?$", m)) {
        psCmd := Trim(m2)
        if (psCmd = "") {
            ; bare "ps": run the fenced code block from the reply exactly as written
            psCmd := g_PsBlock
            if (Trim(psCmd) = "") {
                g_PsOut .= "PS> (no PowerShell code block found in your reply: put the code in ONE fenced code block)`n"
                return
            }
        } else if (StrLen(psCmd) >= 2) {
            ; one-liner: the model sometimes wraps the whole command in quotes, which PowerShell would just print. Unwrap it.
            q1 := SubStr(psCmd, 1, 1)
            if ((q1 = Chr(34) || q1 = "'") && SubStr(psCmd, 0) = q1 && !InStr(SubStr(psCmd, 2, StrLen(psCmd) - 2), q1))
                psCmd := Trim(SubStr(psCmd, 2, StrLen(psCmd) - 2))
        }
        if (g_PsVisible)
            Agent_RunPSVisible(psCmd)
        else
            Agent_RunPS(psCmd)
    } else if (RegExMatch(cmdStr, "i)^sleep\s+(\d+)", m)) {
        ms := m1 + 0
        if (ms > 4000)
            ms := 4000
        Agent_Sleep(ms)
    } else
        Agent_Fail("unknown or malformed command: " . cmdStr)
}

; failures go back to the model with the next screen
Agent_Fail(msg) {
    global g_PsOut
    g_PsOut .= "Action failed: " . msg . "`n"
}

; returns Send syntax, or "" if any part is not a real key (never guesses Enter)
Agent_NormalizeLiteralKeyCombos(keys) {
    keys := Trim(keys)
    if (!InStr(keys, "+"))
        return keys

    parts := [], mods := ""
    Loop, Parse, keys, +
    {
        part := Trim(A_LoopField)
        if (part = "")
            continue
        parts.Push(part)
    }
    if (parts.MaxIndex() < 2)
        return keys

    Loop, % parts.MaxIndex() - 1
    {
        part := Trim(parts[A_Index])
        StringLower, part, part
        if (part = "ctrl" || part = "control")
            mods .= "^"
        else if (part = "lctrl" || part = "leftctrl")
            mods .= "^"
        else if (part = "rctrl" || part = "rightctrl")
            mods .= "^"
        else if (part = "alt")
            mods .= "!"
        else if (part = "lalt" || part = "leftalt")
            mods .= "!"
        else if (part = "ralt" || part = "rightalt")
            mods .= "!"
        else if (part = "shift")
            mods .= "+"
        else if (part = "lshift" || part = "leftshift")
            mods .= "+"
        else if (part = "rshift" || part = "rightshift")
            mods .= "+"
        else if (part = "win" || part = "windows" || part = "super" || part = "meta")
            mods .= "#"
        else if (part = "lwin" || part = "leftwin")
            mods .= "#"
        else if (part = "rwin" || part = "rightwin")
            mods .= "#"
        else
            return keys
    }

    finalKey := Trim(parts[parts.MaxIndex()])
    if (SubStr(finalKey, 1, 1) = "{" && SubStr(finalKey, 0) = "}")
        finalKey := SubStr(finalKey, 2, StrLen(finalKey) - 2)
    StringLower, lowerFinal, finalKey
    lowerFinal := Trim(lowerFinal)
    alias := {return: "Enter", escape: "Esc", del: "Delete", bs: "Backspace", pageup: "PgUp", pagedown: "PgDn", tab: "Tab", enter: "Enter", esc: "Esc", delete: "Delete", backspace: "Backspace", home: "Home", end: "End", insert: "Insert", up: "Up", down: "Down", left: "Left", right: "Right", space: "Space", printscreen: "PrintScreen", appskey: "AppsKey"}
    if (alias.HasKey(lowerFinal))
        finalKey := alias[lowerFinal]
    else if (RegExMatch(lowerFinal, "^f([1-9]|1[0-2])$"))
        finalKey := "F" . SubStr(lowerFinal, 2)
    else if (StrLen(finalKey) = 1)
        StringLower, finalKey, finalKey
    return mods . "{" . finalKey . "}"
}

Agent_NormalizeKeys(keys) {
    static alias := {return: "Enter", escape: "Esc", del: "Delete", bs: "Backspace", pageup: "PgUp", pagedown: "PgDn", win: "LWin", windows: "LWin"}
    out := "", pos := 1
    keys := Trim(keys)
    while (pos <= StrLen(keys)) {
        if (!RegExMatch(keys, "O)\G\s*([\^!+#]*)(\{[^}]+\}|\{\}\}|[^\s{}^!+#]+|[\^!+#])", t, pos))
            return ""
        pos += t.Len(0), mods := t.Value(1), k := t.Value(2), n := ""
        if (StrLen(k) > 1 && SubStr(k, 1, 1) = "{")
            k := SubStr(k, 2, -1)
        if (RegExMatch(k, "^(\S+)\s+(\d+)$", r))
            k := r1, n := " " . Min(r2, 50)
        if (alias.HasKey(k))
            k := alias[k]
        if (StrLen(k) = 1) {
            if (mods != "")
                StringLower, k, k
        } else if (!RegExMatch(k, "i)^(Enter|Tab|Esc|Delete|Backspace|Home|End|PgUp|PgDn|Insert|Up|Down|Left|Right|Space|F([1-9]|1\d|2[0-4])|PrintScreen|AppsKey|LWin|RWin)$"))
            return ""
        out .= mods . "{" . k . n . "}"
    }
    return out
}


; ============================================================================
; 6. PURE AHK v1 MINIMAL GDI+ LIBRARY (64-BIT SAFE Ptr TYPES)
; ============================================================================

Gdip_Startup() {
    if (!DllCall("GetModuleHandle", "Str", "gdiplus", "Ptr"))
        DllCall("LoadLibrary", "Str", "gdiplus")
    VarSetCapacity(si, A_PtrSize = 8 ? 24 : 16, 0)
    NumPut(1, si, 0, "UInt")
    pToken := 0
    DllCall("gdiplus\GdiplusStartup", "Ptr*", pToken, "Ptr", &si, "Ptr", 0)
    return pToken
}

Gdip_Shutdown(pToken) {
    DllCall("gdiplus\GdiplusShutdown", "Ptr", pToken)
}

CreateDIBSection(w, h) {
    VarSetCapacity(bi, 40, 0)
    NumPut(40, bi, 0, "UInt")
    NumPut(w, bi, 4, "Int")
    NumPut(h, bi, 8, "Int")
    NumPut(1, bi, 12, "UShort")
    NumPut(32, bi, 14, "UShort")
    return DllCall("CreateDIBSection", "Ptr", 0, "Ptr", &bi, "UInt", 0, "Ptr*", 0, "Ptr", 0, "UInt", 0, "Ptr")
}

UpdateLayeredWindow(hwnd, hdc, x, y, w, h, alpha := 255) {
    VarSetCapacity(pt, 8, 0)
    NumPut(x, pt, 0, "Int"), NumPut(y, pt, 4, "Int")
    VarSetCapacity(sz, 8, 0)
    NumPut(w, sz, 0, "Int"), NumPut(h, sz, 4, "Int")
    VarSetCapacity(ptSrc, 8, 0)
    return DllCall("UpdateLayeredWindow", "Ptr", hwnd, "Ptr", 0, "Ptr", &pt, "Ptr", &sz
        , "Ptr", hdc, "Ptr", &ptSrc, "UInt", 0, "UInt*", alpha << 16 | 1 << 24, "UInt", 2)
}

Gdip_GraphicsFromHDC(hdc, ByRef pGraphics) {
    return DllCall("gdiplus\GdipCreateFromHDC", "Ptr", hdc, "Ptr*", pGraphics)
}

Gdip_DeleteGraphics(pGraphics) {
    return DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pGraphics)
}

Gdip_SetSmoothingMode(pGraphics, mode) {
    DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", pGraphics, "Int", 2)
    DllCall("gdiplus\GdipSetCompositingQuality", "Ptr", pGraphics, "Int", 2)
    return DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", pGraphics, "Int", mode)
}

Gdip_SetTextRenderingHint(pGraphics, hint) {
    return DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", pGraphics, "Int", hint)
}

Gdip_GraphicsClear(pGraphics, argb) {
    return DllCall("gdiplus\GdipGraphicsClear", "Ptr", pGraphics, "UInt", argb)
}

Gdip_BrushCreateSolid(argb) {
    pBrush := 0
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb, "Ptr*", pBrush)
    return pBrush
}

Gdip_DeleteBrush(pBrush) {
    return DllCall("gdiplus\GdipDeleteBrush", "Ptr", pBrush)
}

Gdip_CreatePen(argb, width := 1.0) {
    pPen := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", width, "Int", 2, "Ptr*", pPen)
    return pPen
}

Gdip_DeletePen(pPen) {
    return DllCall("gdiplus\GdipDeletePen", "Ptr", pPen)
}

Gdip_FillEllipse(pGraphics, pBrush, x, y, w, h) {
    return DllCall("gdiplus\GdipFillEllipse", "Ptr", pGraphics, "Ptr", pBrush, "Float", x, "Float", y, "Float", w, "Float", h)
}

Gdip_DrawEllipse(pGraphics, pPen, x, y, w, h) {
    return DllCall("gdiplus\GdipDrawEllipse", "Ptr", pGraphics, "Ptr", pPen, "Float", x, "Float", y, "Float", w, "Float", h)
}

Gdip_FillTriangle(pGraphics, pBrush, x1, y1, x2, y2, x3, y3) {
    VarSetCapacity(pts, 24, 0)
    NumPut(x1, pts, 0, "Float"), NumPut(y1, pts, 4, "Float")
    NumPut(x2, pts, 8, "Float"), NumPut(y2, pts, 12, "Float")
    NumPut(x3, pts, 16, "Float"), NumPut(y3, pts, 20, "Float")
    return DllCall("gdiplus\GdipFillPolygon", "Ptr", pGraphics, "Ptr", pBrush, "Ptr", &pts, "Int", 3, "Int", 0)
}

Gdip_DrawTriangle(pGraphics, pPen, x1, y1, x2, y2, x3, y3) {
    VarSetCapacity(pts, 24, 0)
    NumPut(x1, pts, 0, "Float"), NumPut(y1, pts, 4, "Float")
    NumPut(x2, pts, 8, "Float"), NumPut(y2, pts, 12, "Float")
    NumPut(x3, pts, 16, "Float"), NumPut(y3, pts, 20, "Float")
    return DllCall("gdiplus\GdipDrawPolygon", "Ptr", pGraphics, "Ptr", pPen, "Ptr", &pts, "Int", 3)
}

Gdip_CreateRoundedRectPath(x, y, w, h, r) {
    pPath := 0
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", pPath)
    d := r * 2
    if (d > w)
        d := w
    if (d > h)
        d := h
    DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x, "Float", y, "Float", d, "Float", d, "Float", 180, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x + w - d, "Float", y, "Float", d, "Float", d, "Float", 270, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x + w - d, "Float", y + h - d, "Float", d, "Float", d, "Float", 0, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", x, "Float", y + h - d, "Float", d, "Float", d, "Float", 90, "Float", 90)
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", pPath)
    return pPath
}

Gdip_FillRoundedRectangle(pGraphics, pBrush, x, y, w, h, r) {
    pPath := Gdip_CreateRoundedRectPath(x, y, w, h, r)
    res := DllCall("gdiplus\GdipFillPath", "Ptr", pGraphics, "Ptr", pBrush, "Ptr", pPath)
    DllCall("gdiplus\GdipDeletePath", "Ptr", pPath)
    return res
}

Gdip_DrawRoundedRectangle(pGraphics, pPen, x, y, w, h, r) {
    pPath := Gdip_CreateRoundedRectPath(x, y, w, h, r)
    res := DllCall("gdiplus\GdipDrawPath", "Ptr", pGraphics, "Ptr", pPen, "Ptr", pPath)
    DllCall("gdiplus\GdipDeletePath", "Ptr", pPath)
    return res
}

Gdip_DrawText(pGraphics, text, x, y, w, h, fontName := "Segoe UI", fontSize := 10, argb := 0xFFFFFFFF, bold := false, center := false) {
    pFam := 0, pFont := 0, pFmt := 0
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", fontName, "Ptr", 0, "Ptr*", pFam)
    DllCall("gdiplus\GdipCreateFont", "Ptr", pFam, "Float", fontSize, "Int", bold ? 1 : 0, "Int", 0, "Ptr*", pFont)
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", pFmt)
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", pFmt, "Int", center ? 1 : 0)
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", pFmt, "Int", 1)
    pBrush := Gdip_BrushCreateSolid(argb)
    VarSetCapacity(rc, 16, 0)
    NumPut(x, rc, 0, "Float"), NumPut(y, rc, 4, "Float")
    NumPut(w, rc, 8, "Float"), NumPut(h, rc, 12, "Float")
    DllCall("gdiplus\GdipDrawString", "Ptr", pGraphics, "WStr", text, "Int", -1
        , "Ptr", pFont, "Ptr", &rc, "Ptr", pFmt, "Ptr", pBrush)
    Gdip_DeleteBrush(pBrush)
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pFmt)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", pFont)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", pFam)
}

Gdip_DrawTextExact(pGraphics, text, x, y, w, h, fontName, fontPx, argb, vAlign := 1) {
    pFam := 0, pFont := 0, pGen := 0, pFmt := 0
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", fontName, "Ptr", 0, "Ptr*", pFam)
    DllCall("gdiplus\GdipCreateFont", "Ptr", pFam, "Float", fontPx, "Int", 0, "Int", 2, "Ptr*", pFont)   ; UnitPixel = 2
    DllCall("gdiplus\GdipStringFormatGetGenericTypographic", "Ptr*", pGen)
    DllCall("gdiplus\GdipCloneStringFormat", "Ptr", pGen, "Ptr*", pFmt)
    DllCall("gdiplus\GdipSetStringFormatFlags", "Ptr", pFmt, "Int", 0x0004 | 0x0800 | 0x1000)   ; NoFitBlackBox | MeasureTrailingSpaces | NoWrap
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", pFmt, "Int", 0)
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", pFmt, "Int", vAlign)
    pBrush := Gdip_BrushCreateSolid(argb)
    VarSetCapacity(rc, 16, 0)
    NumPut(x, rc, 0, "Float"), NumPut(y, rc, 4, "Float")
    NumPut(w, rc, 8, "Float"), NumPut(h, rc, 12, "Float")
    DllCall("gdiplus\GdipDrawString", "Ptr", pGraphics, "WStr", text, "Int", -1, "Ptr", pFont, "Ptr", &rc, "Ptr", pFmt, "Ptr", pBrush)
    Gdip_DeleteBrush(pBrush)
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pFmt)
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pGen)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", pFont)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", pFam)
}

; Splits text on explicit newlines and wraps each line to maxW, returning [{txt, w}, ...].
Gdip_WrapLines(pGraphics, text, fontName, fontPx, maxW) {
    out := []
    if (text = "")
        return out
    rawLines := StrSplit(StrReplace(text, "`r"), "`n")
    for _, raw in rawLines {
        if (raw = "") {
            out.Push({txt: "", w: 0})
            continue
        }
        cur := ""
        curW := 0
        words := RegExMatch(raw, "\s") ? StrSplit(raw, " ") : [raw]
        for wIdx, word in words {
            piece := (wIdx > 1 ? " " : "") . word
            test := cur . piece
            tw := Gdip_MeasureTextExact(pGraphics, test, fontName, fontPx)
            if (tw <= maxW || cur = "") {
                if (tw <= maxW) {
                    cur := test, curW := tw
                } else {
                    ; single word wider than maxW: break by character so long unbroken strings wrap/scroll cleanly
                    Loop, Parse, piece
                    {
                        cTest := cur . A_LoopField
                        cw := Gdip_MeasureTextExact(pGraphics, cTest, fontName, fontPx)
                        if (cw > maxW && cur != "") {
                            out.Push({txt: cur, w: curW})
                            cur := A_LoopField
                            curW := Gdip_MeasureTextExact(pGraphics, cur, fontName, fontPx)
                        } else {
                            cur := cTest, curW := cw
                        }
                    }
                }
            } else {
                out.Push({txt: cur, w: curW})
                cur := word
                curW := Gdip_MeasureTextExact(pGraphics, cur, fontName, fontPx)
            }
        }
        out.Push({txt: cur, w: curW})
    }
    return out
}

Gdip_MeasureTextExact(pGraphics, text, fontName, fontPx) {
    if (text = "")
        return 0
    pFam := 0, pFont := 0, pGen := 0, pFmt := 0
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", fontName, "Ptr", 0, "Ptr*", pFam)
    DllCall("gdiplus\GdipCreateFont", "Ptr", pFam, "Float", fontPx, "Int", 0, "Int", 2, "Ptr*", pFont)
    DllCall("gdiplus\GdipStringFormatGetGenericTypographic", "Ptr*", pGen)
    DllCall("gdiplus\GdipCloneStringFormat", "Ptr", pGen, "Ptr*", pFmt)
    DllCall("gdiplus\GdipSetStringFormatFlags", "Ptr", pFmt, "Int", 0x0004 | 0x0800 | 0x1000)   ; NoFitBlackBox | MeasureTrailingSpaces | NoWrap
    VarSetCapacity(lay, 16, 0), VarSetCapacity(out, 16, 0)
    NumPut(4000, lay, 8, "Float"), NumPut(200, lay, 12, "Float")
    DllCall("gdiplus\GdipMeasureString", "Ptr", pGraphics, "WStr", text, "Int", -1, "Ptr", pFont, "Ptr", &lay, "Ptr", pFmt, "Ptr", &out, "Int*", 0, "Int*", 0)
    w := NumGet(out, 8, "Float")
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pFmt)
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pGen)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", pFont)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", pFam)
    return w
}

Gdip_BitmapToJpegBase64(pBitmap, quality := 50) {
    ; JPEG CLSID {557CF401-1A04-11D3-9A73-0000F81EF32E}
    VarSetCapacity(clsidJpeg, 16, 0)
    DllCall("ole32\CLSIDFromString", "WStr", "{557CF401-1A04-11D3-9A73-0000F81EF32E}", "Ptr", &clsidJpeg)

    ; EncoderQuality GUID {1D5BE4B5-FA4A-452D-9CDD-5DB35105E7EB}
    VarSetCapacity(guidQual, 16, 0)
    DllCall("ole32\CLSIDFromString", "WStr", "{1D5BE4B5-FA4A-452D-9CDD-5DB35105E7EB}", "Ptr", &guidQual)

    VarSetCapacity(qualVal, 8, 0)
    NumPut(quality, qualVal, 0, "UInt")
    ; EncoderParameters struct (64-bit aligned)
    epSize := (A_PtrSize = 8) ? 40 : 32
    VarSetCapacity(ep, epSize, 0)
    NumPut(1, ep, 0, "UInt")
    offGuid := (A_PtrSize = 8) ? 8 : 4
    DllCall("RtlMoveMemory", "Ptr", &ep + offGuid, "Ptr", &guidQual, "UPtr", 16)
    NumPut(1, ep, offGuid + 16, "UInt")
    NumPut(4, ep, offGuid + 20, "UInt") ; EncoderParameterValueTypeLong
    NumPut(&qualVal, ep, offGuid + 24, "Ptr")

    pStream := 0
    if (DllCall("ole32\CreateStreamOnHGlobal", "Ptr", 0, "Int", 1, "Ptr*", pStream) != 0)
        return ""
    hr := DllCall("gdiplus\GdipSaveImageToStream", "Ptr", pBitmap, "Ptr", pStream, "Ptr", &clsidJpeg, "Ptr", &ep)
    if (hr != 0) {
        ObjRelease(pStream)
        return ""
    }

    hMem := 0
    DllCall("ole32\GetHGlobalFromStream", "Ptr", pStream, "Ptr*", hMem)
    size := DllCall("GlobalSize", "Ptr", hMem, "UPtr")
    pData := DllCall("GlobalLock", "Ptr", hMem, "Ptr")
    ; GlobalSize is the size of the memory block, not of the JPEG: it usually ends in padding bytes, which ChatGPT rejects
    ; ("The selected image is invalid"). Cut the data at the real end of the JPEG, the last FF D9 marker.
    if (pData && size > 4) {
        i := size - 2
        lowest := (size > 65536) ? size - 65536 : 0
        while (i >= lowest) {
            if (NumGet(pData + 0, i, "UChar") = 0xFF && NumGet(pData + 0, i + 1, "UChar") = 0xD9) {
                size := i + 2
                break
            }
            i--
        }
    }

    b64 := ""
    if (pData && size > 0) {
        chars := 0
        ; CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF = 0x40000001
        DllCall("crypt32\CryptBinaryToStringW", "Ptr", pData, "UInt", size, "UInt", 0x40000001, "Ptr", 0, "UInt*", chars)
        if (chars > 0) {
            VarSetCapacity(outBuf, chars * 2, 0)
            DllCall("crypt32\CryptBinaryToStringW", "Ptr", pData, "UInt", size, "UInt", 0x40000001, "WStr", outBuf, "UInt*", chars)
            b64 := outBuf
        }
    }
    DllCall("GlobalUnlock", "Ptr", hMem)
    ObjRelease(pStream)
    return b64
}

; Cheap sampled hash of a string (length + sampled DJB2), used to detect an unchanged screen
Skydive_Sig(s) {
    n := StrLen(s), step := (n > 6000) ? Floor(n / 6000) : 1, h := 5381, i := 1
    while (i <= n) {
        h := (h * 33 + Asc(SubStr(s, i, 1))) & 0x7FFFFFFF
        i += step
    }
    return n . ":" . h
}

; ============================================================================
; 7. PURE AHK v1 JSON PARSER & SERIALIZER (Jxon_Load / Jxon_Dump)
; ============================================================================

Jxon_Load(ByRef src, args*) {
    static q := Chr(34)
    key := "", is_key := false
    stack := [ tree := [] ]
    is_arr := { (tree): 1 }
    next := q . "{[01234567890-tfn"
    pos := 0
    while ((ch := SubStr(src, ++pos, 1)) != "") {
        if InStr(" `t`n`r", ch)
            continue
        if !InStr(next, ch, true)
            throw Exception("Unexpected char '" . ch . "' at pos " . pos)

        is_array := is_arr[obj := stack[1]]

        if i := InStr("{[", ch) {
            val := (i = 1) ? Object() : Array()
            is_array ? obj.Push(val) : (obj[key] := val)
            stack.InsertAt(1, val)
            is_arr[val] := !(is_key := (i = 1))
            next := q . (is_key ? "}" : "{[]0123456789-tfn")
        } else if InStr("}]", ch) {
            stack.RemoveAt(1)
            next := stack[1] == tree ? "" : (is_arr[stack[1]] ? "]," : "},")
        } else if InStr(",:", ch) {
            is_key := (!is_array && ch == ",")
            next := is_key ? q : q . "{[0123456789-tfn"
        } else {
            if (ch == q) {
                i := pos
                while i := InStr(src, q,, i + 1) {
                    val := StrReplace(SubStr(src, pos + 1, i - pos - 1), "\\", "\u005C")
                    static end := A_AhkVersion < "2" ? 0 : -1
                    if (SubStr(val, end) != "\")
                        break
                }
                if !i
                    throw Exception("Missing closing quote at pos " . pos)
                pos := i
                val := StrReplace(val, "\/", "/")
                val := StrReplace(val, "\" . q, q)
                val := StrReplace(val, "\b", "`b")
                val := StrReplace(val, "\f", "`f")
                val := StrReplace(val, "\n", "`n")
                val := StrReplace(val, "\r", "`r")
                val := StrReplace(val, "\t", "`t")
                i := 0
                while i := InStr(val, "\",, i + 1) {
                    if (SubStr(val, i + 1, 1) != "u")
                        continue
                    hex := SubStr(val, i + 2, 4)
                    val := SubStr(val, 1, i - 1) . Chr("0x" . hex) . SubStr(val, i + 6)
                }
                if is_key {
                    key := val, next := ":"
                    continue
                }
            } else {
                val := SubStr(src, pos, i := RegExMatch(src, "[\]\},\s]|$",, pos) - pos)
                if (val == "true")
                    val := true
                else if (val == "false")
                    val := false
                else if (val == "null")
                    val := ""
                else
                    val := val + 0
                pos += i - 1
            }
            is_array ? obj.Push(val) : (obj[key] := val)
            next := obj == tree ? "" : (is_array ? "]," : "},")
        }
    }
    return tree[1]
}

Jxon_Dump(obj, indent := "", lvl := 1) {
    static q := Chr(34)
    if IsObject(obj) {
        is_array := 0
        for k in obj
            is_array := (k == A_Index)
        until !is_array

        out := ""
        for k, v in obj {
            if (is_array)
                out .= (A_Index > 1 ? "," : "") . Jxon_Dump(v, indent, lvl + 1)
            else
                out .= (A_Index > 1 ? "," : "") . Jxon_Dump(k) . ":" . Jxon_Dump(v, indent, lvl + 1)
        }
        return is_array ? ("[" . out . "]") : ("{" . out . "}")
    } else if (ObjGetCapacity([obj], 1) = "") {
        return obj
    } else {
        str := obj
        str := StrReplace(str, "\", "\\")
        str := StrReplace(str, q, "\" . q)
        str := StrReplace(str, "/", "\/")
        str := StrReplace(str, "`b", "\b")
        str := StrReplace(str, "`f", "\f")
        str := StrReplace(str, "`n", "\n")
        str := StrReplace(str, "`r", "\r")
        str := StrReplace(str, "`t", "\t")
        return q . str . q
    }
}

; ============================== EXECUTE AS YOU TYPE ===========================
Chat_Capture(on, keep := false) {
    global g_Hook, g_Buf, g_Hold, g_Paused, g_SelAll, g_SentLen
    g_Paused := false, g_SelAll := false
    if (IsObject(g_Hook))
        g_Hook.Stop()
    g_Hook := ""
    SetTimer, Chat_Tick, Off
    SetTimer, Chat_Poll, Off
    SetTimer, Pause_Hide, Off
    if (!on)
        return
    if (!keep)
        g_Buf := "", g_SentLen := 0, g_Ghost := "", g_SentTick := 0, Ghost_Place(0)
    g_Hold := false
    g_Hook := InputHook("I B L16383")   ; B: Backspace arrives as a character, in order   ; I: the agent's own keystrokes pass through to the target app
    g_Hook.OnChar := Func("Chat_OnChar")
    g_Hook.OnKeyDown := Func("Chat_OnKey")
    g_Hook.KeyOpt("{Enter}{NumpadEnter}{Backspace}{Escape}{Space}{Tab}{Delete}", "+SN")
    global g_Seen := 0
    g_Hook.Start()
    SetTimer, Chat_Poll, 30
    Chat_Show()
    SetTimer, Chat_Tick, 100
    Critical, Off
}

Chat_Click() {
    global g_CmdX, g_CmdY, g_CmdW, g_CmdH, g_Buf
    global g_OrbX, g_OrbY, g_OrbSize, g_CmdOpen
    UI_GetCursor(mx, my)
    ; click on the orb: let the orb toggle the pill itself (do not pause it)
    if (mx >= g_OrbX && mx < g_OrbX + g_OrbSize && my >= g_OrbY && my < g_OrbY + g_OrbSize) {
        UI_HideCmdBar()
        return
    }
    inside := (mx >= g_CmdX && mx < g_CmdX + g_CmdW && my >= g_CmdY && my < g_CmdY + g_CmdH)
    if (inside && mx >= g_CmdX + g_CmdW - 34) {
        if (Trim(g_Buf) = "")
            Voice_Start()
        else
            Chat_Flush(true)
        return
    }
    Chat_Pause(!inside)
}

; Small tooltip bubble under the mic button, with a tail pointing up at the mic.
UI_ShowMicPopover(text, durationMs := 2200) {
    static hwnd := 0
    global g_CmdX, g_CmdY, g_CmdW, g_CmdH
    if (!hwnd) {
        Gui, MicPop:New, +AlwaysOnTop -Caption +ToolWindow +E0x80000 +E0x20 +E0x08000000 +Hwndhwnd
        Gui, MicPop:Show, x0 y0 w10 h10 Hide
    }
    ; measure text with the real font (Segoe UI 10.5, semibold-ish) using a memory DC
    fs := 10.5
    tw := UI_MeasureTextW(text, "Segoe UI", fs)
    h := 34
    tailH := 8
    totH := h + tailH
    w := Max(96, tw + 30)
    hbm := CreateDIBSection(w, totH)
    hdc2 := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    DllCall("SelectObject", "Ptr", hdc2, "Ptr", hbm, "Ptr")
    pG := 0
    Gdip_GraphicsFromHDC(hdc2, pG)
    Gdip_SetSmoothingMode(pG, 4)
    Gdip_SetTextRenderingHint(pG, 4)
    Gdip_GraphicsClear(pG, 0x00000000)
    ; bubble body
    pBg := Gdip_BrushCreateSolid(0xFFF8FAFC)
    Gdip_FillRoundedRectangle(pG, pBg, 1, tailH, w - 2, h - 2, 9)
    Gdip_DeleteBrush(pBg)
    pRim := Gdip_CreatePen(0xFF6B7280, 1)
    Gdip_DrawRoundedRectangle(pG, pRim, 1, tailH, w - 2, h - 2, 9)
    Gdip_DeletePen(pRim)
    ; tail pointing up at the mic (centered under the mic button)
    VarSetCapacity(pts, 24, 0)
    px := Max(8, Min(g_CmdX + g_CmdW - 21 - Round(w / 2), A_ScreenWidth - w - 8))
    midX := Max(12, Min(g_CmdX + g_CmdW - 21 - px, w - 12))
    NumPut(midX - 6, pts, 0, "Float"),  NumPut(tailH + 1, pts, 4, "Float")
    NumPut(midX + 6, pts, 8, "Float"),  NumPut(tailH + 1, pts, 12, "Float")
    NumPut(midX,     pts, 16, "Float"), NumPut(0,        pts, 20, "Float")
    pTail := Gdip_BrushCreateSolid(0xFFF8FAFC)
    DllCall("gdiplus\GdipFillPolygon", "Ptr", pG, "Ptr", pTail, "Ptr", &pts, "Int", 3, "Int", 0)
    Gdip_DeleteBrush(pTail)
    ; white centered text
    Gdip_DrawText(pG, text, 0, tailH, w, h, "Segoe UI", fs, 0xFF1F2937, true, true)
    ; position: centered on the mic button (right end of the pill)
    py := g_CmdY + g_CmdH + 4
    UpdateLayeredWindow(hwnd, hdc2, px, py, w, totH)
    Gui, MicPop:Show, NA
    Gdip_DeleteGraphics(pG)
    DllCall("DeleteObject", "Ptr", hbm)
    DllCall("DeleteDC", "Ptr", hdc2)
    SetTimer, MicPop_Hide, -%durationMs%
}

UI_MeasureTextW(text, fontName := "Segoe UI", size := 10.5, bold := false) {
    hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", fontName, "Ptr", 0, "Ptr*", pFam)
    DllCall("gdiplus\GdipCreateFont", "Ptr", pFam, "Float", size, "Int", bold ? 1 : 0, "Int", 0, "Ptr*", pFont)
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", pFmt)
    DllCall("gdiplus\GdipCreateGraphicsFromHDC", "Ptr", hdc, "Ptr*", pGr)
    VarSetCapacity(lay, 16, 0), VarSetCapacity(outr, 16, 0)
    NumPut(0, lay, 0, "Float"), NumPut(0, lay, 4, "Float"), NumPut(4000, lay, 8, "Float"), NumPut(200, lay, 12, "Float")
    DllCall("gdiplus\GdipMeasureString", "Ptr", pGr, "WStr", text, "Int", -1, "Ptr", pFont, "Ptr", &lay, "Ptr", pFmt, "Ptr", &outr, "Int*", 0, "Int*", 0)
    w := NumGet(outr, 8, "Float")
    if (w <= 0 || w > 1000)
        w := StrLen(text) * 7 + 4
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pGr)
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", pFmt)
    DllCall("gdiplus\GdipDeleteFont", "Ptr", pFont)
    DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", pFam)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
    return Round(w)
}

MicPop_Hide:
    Gui, MicPop:Hide
return

Chat_Pause(pause) {
    global g_Paused, g_Partial, g_Hook
    if (pause = g_Paused)
        return
    if (!pause) {
        global hCmd
        WinActivate, ahk_id %hCmd%
        GuiControl, Cmd:Focus, CmdInput
        Chat_Capture(true, true)
        return
    }
    if (IsObject(g_Hook))
        g_Hook.Stop()
    g_Hook := ""
    SetTimer, Chat_Tick, Off
    g_Paused := true, g_Partial := false
    global g_Buf
    if (Trim(g_Buf) = "")
        SetTimer, Pause_Hide, -4000
    Chat_Redraw()
}

Chat_Show() {
    global g_Buf, hCmdEdit, g_SelAll, g_CaretOn
    GuiControl, Cmd:, CmdInput, %g_Buf%
    pos := DllCall("GetWindowTextLengthW", "Ptr", hCmdEdit)
    g_CaretOn := true
    DllCall("SendMessageW", "Ptr", hCmdEdit, "UInt", 0x00B1, "Ptr", g_SelAll ? 0 : pos, "Ptr", g_SelAll ? -1 : pos)
    UI_CmdResize()
    Chat_Redraw()
}

; erase and repaint the whole text window and its field (no stale carets)
Cmd_Wipe() {
    global hCmd
    DllCall("RedrawWindow", "Ptr", hCmd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
}

; Coalesced redraw for per-keystroke updates. Each Chat_Show is a full text
; swap + GDI+ layered repaint (~10-20ms); calling it synchronously on every
; character during fast typing saturates the InputHook callback and keystrokes
; get dropped or duplicated. g_Buf is always updated synchronously, only the
; expensive UI work is debounced to one repaint per ~30ms burst.
Chat_ShowCoalesced() {
    global g_ShowPending
    if (g_ShowPending)
        return   ; repaint already queued: re-arming would postpone it for as long as typing continues
    g_ShowPending := true
    SetTimer, Chat_ShowFlush, -25, 2   ; outrank the orb animation so scrolling stays caught up with typing
}

Chat_ShowFlush:
    if (g_ShowPending) {
        g_ShowPending := false
        Chat_Show()
    }
return

Chat_Redraw() {
    global g_CmdX, g_CmdY, g_CmdW, g_CmdH
    UI_RenderCmdBg(g_CmdX, g_CmdY, g_CmdW, g_CmdH)
}

; Callbacks only wake Chat_Sync: some get lost under load, but the hook's Input buffer never does.
Chat_OnChar(ih, ch) {
    Critical
    Chat_Sync()
    if (!IsObject(ih))   ; Ctrl+A/C/V/X/Z hotkeys
        Chat_Type(ch)
}

Chat_OnKey(ih, vk, sc) {
    Critical
    global g_Buf, g_KeyTick, g_Hold, g_SelAll, g_Undo, g_SentLen
    Chat_Sync()
    if (vk = 46 && g_SelAll) {   ; Delete removes a Ctrl+A selection
        g_Undo := g_Buf, g_Buf := "", g_SelAll := false, g_SentLen := 0
        g_Hold := true, g_KeyTick := A_TickCount
        Chat_Show()
    }
}

; applies every not-yet-seen character of the hook's buffer, in typing order
Chat_Sync() {
    Critical
    global g_Hook, g_Seen
    hook := g_Hook
    while (IsObject(hook) && hook = g_Hook) {
        all := hook.Input
        if (g_Seen >= StrLen(all))
            break
        g_Seen += 1
        c := SubStr(all, g_Seen, 1)
        code := Ord(c)
        if (code != 1 && code != 3 && code != 8 && code != 22 && code != 24 && code != 26 && code != 127)   ; the hotkeys handle these
            Chat_Type(c)
    }
}

Chat_Type(ch) {
    global g_Buf, g_KeyTick, g_Hold, g_SelAll, g_Undo, g_SentLen, g_Loading
    code := Ord(ch)
    if (g_Loading && code != 27)
        return   ; nothing is typed over "Loading..."; Esc still closes the pill
    if (code = 1 || code = 3 || code = 24 || code = 26) {   ; Ctrl+A / C / X / Z
        if (code = 1)
            g_SelAll := (g_Buf != "")
        else if (code = 26)
            tmp := g_Buf, g_Buf := g_Undo, g_Undo := tmp, g_SelAll := false
        else if (g_Buf != "") {
            Clipboard := g_Buf
            if (code = 24)
                g_Undo := g_Buf, g_Buf := "", g_SelAll := false
        }
        g_KeyTick := A_TickCount, g_Hold := true
        Chat_Show()
    } else if (code = 9) {   ; Tab: autocomplete /settings
        if (g_Buf != "" && StrLen(g_Buf) < 9 && SubStr("/settings", 1, StrLen(g_Buf)) = Format("{:L}", g_Buf)) {
            g_Buf := "/settings", g_KeyTick := A_TickCount
            Chat_Show()
        }
    } else if (code = 27) {   ; Esc: clear first, then close
        if (Trim(g_Buf) != "")
            Chat_ClearDraft()
        else
            SetTimer, Chat_Close, -1
    } else if (code = 8 || code = 127) {   ; Backspace / Ctrl+Backspace
        if (g_Buf = "")
            return
        g_Undo := g_Buf
        wasSelAll := g_SelAll
        if (g_SelAll)
            g_Buf := "", g_SelAll := false, g_SentLen := 0
        else if (code = 127)
            g_Buf := RegExReplace(g_Buf, "\S*\s*$")
        else {
            last := Ord(SubStr(g_Buf, 0))   ; emoji = two UTF-16 units
            g_Buf := SubStr(g_Buf, 1, (last >= 0xDC00 && last <= 0xDFFF) ? -2 : -1)
        }
        g_Hold := true, g_KeyTick := A_TickCount
        if (wasSelAll || g_Buf = "")
            Chat_Show()
        else
            Chat_ShowCoalesced()
    } else if (code = 10 || code = 13) {
        if (!GetKeyState("Shift", "P")) {
            Chat_Flush()
            return
        }
        g_Undo := g_Buf
        if (g_SelAll)
            g_Buf := "", g_SelAll := false
        g_Buf .= "`n", g_KeyTick := A_TickCount
        Chat_Show()
    } else if (code >= 32 || code = 22) {
        if (code = 22)
            ch := StrReplace(Clipboard, "`r")
        if (ch = "")
            return
        g_Undo := g_Buf
        if (g_SelAll)
            g_Buf := "", g_SelAll := false, g_SentLen := 0
        g_Buf .= ch, g_KeyTick := A_TickCount, g_Hold := false
        Chat_ShowCoalesced()
    }
}

Chat_Poll:
    Chat_Sync()
    if (IsObject(g_Hook) && !g_Hook.InProgress)   ; buffer full: start a fresh hook
        Chat_Capture(true, true)
return

; Clears the typed draft (the box stays open).
Chat_ClearDraft() {
    global g_Buf, g_SentLen, g_SelAll, g_Undo, CmdInput
    g_Undo := g_Buf, g_Buf := "", g_SentLen := 0, g_SelAll := false
    GuiControl, Cmd:, CmdInput,
    UI_CmdResize()
    Chat_Redraw()
}

; Enter sent a prompt: the wide bar gives way to the compact Working capsule under the orb.
Chat_Collapse() {
    global g_ShowDots, g_AgentState
    UI_HideCmdBar()
    if (g_AgentState = "idle")
        g_AgentState := "thinking"
    g_ShowDots := true
    UI_RenderThinkingDots()
}

; ===== /settings modal (saved to %TEMP%\SkydiveAHK\settings.ini) =====

Settings_Defaults() {
    global g_SetFrames := 5, g_SetFps := 2, g_SetLive := true, g_SetWords := 5
    global g_SetUiaDepth := 12, g_SetUiaCap := 400, g_SetCapPx := 600, g_SetCapIdx := 3
    global g_SetDebug := false, g_SetReasoningEffort := "none"
    global g_SetFileDir := A_Temp . "\SkydiveAHK", g_SetFile := A_Temp . "\SkydiveAHK\settings.ini"
    FileDelete, %A_ScriptDir%\api_debug.log
    FileDelete, %A_ScriptDir%\skydive_keys.log
    FileDelete, %A_ScriptDir%\ocr_debug.txt
    FileDelete, %A_ScriptDir%\skydive_last_vision.jpg
}

; ----- custom-drawn settings window (layered GDI+, per-pixel alpha) -----
; ----- settings window: white panel, black accent, fixed position (layered GDI+) -----
; ----- settings window: white panel, black accent, animated toggles (layered GDI+) -----
Settings_Open() {
    global SD, API_MODEL, API_KEY, g_WebViewMode, FAST_MODE, g_AutoFlush, g_PsVisible
    global g_SetFrames, g_SetFps, g_SetLive, g_SetWords, g_SetUiaDepth, g_SetUiaCap, g_SetCapIdx
    global g_SetDebug, g_SetReasoningEffort
    static hooked := false
    SD_Close()
    z := Min(A_ScreenDPI / 96, (A_ScreenHeight - 48) / 814)
    SD := {z: z, pw: Round(480 * z), ph: Round(814 * z), hover: "", down: "", showKey: false, cur: {}, tgt: {}, fonts: {}, fmts: {}}
    SD.x := (A_ScreenWidth - SD.pw) // 2, SD.y := (A_ScreenHeight - SD.ph) // 2
    SD.hbm := CreateDIBSection(SD.pw, SD.ph)
    SD.dc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    SD.old := DllCall("SelectObject", "Ptr", SD.dc, "Ptr", SD.hbm, "Ptr")
    effortLevels := ["none", "minimal", "low", "medium", "high", "xhigh", "max"]
    effortIdx := 1
    Loop, % effortLevels.Length()
        if (effortLevels[A_Index] = g_SetReasoningEffort)
            effortIdx := A_Index
    SD.v := {web: g_WebViewMode, live: g_SetLive, frames: g_SetFrames, fps: g_SetFps, cap: g_SetCapIdx
        , fast: FAST_MODE, auto: g_AutoFlush, words: g_SetWords, depth: g_SetUiaDepth, max: g_SetUiaCap
        , debug: g_SetDebug, reasoning: effortIdx, psvis: g_PsVisible}

    Gui, SDWin:New, -Caption +ToolWindow +AlwaysOnTop -DPIScale +Hwndh, Skydive Settings
    Gui, SDWin:Color, FFFFFF
    SD.hwnd := h
    sx := SD.x, sy := SD.y, pw := SD.pw, ph := SD.ph, hw := SD.hwnd
    Gui, SDWin:Show, x%sx% y%sy% w%pw% h%ph%
    rr := Round(40 * SD.z)
    WinSet, Region, 0-0 w%pw% h%ph% R%rr%-%rr%, ahk_id %hw%
    SD.model := SD_MakeEdit("SDModel", API_MODEL, "", 192, 160, 248, 20)
    SD.key := SD_MakeEdit("SDKey", API_KEY, "Password", 192, 196, 206, 20)
    SD.base := SD_MakeEdit("SDBase", API_BASE_URL, "", 192, 232, 260, 20)

    if (!hooked) {
        OnMessage(0x201, Func("SD_Down"))
        OnMessage(0x0F, Func("SD_Paint"))
        fn := Func("SD_Active")
        Hotkey, If, % fn
        Hotkey, Esc, SDEsc
        Hotkey, Enter, SDEnter
        Hotkey, If
        hooked := true
    }
    SD_Render()
    SD_PlaceEdits()
    SetTimer, SDTick, 16
}

SD_MakeEdit(name, value, extra, lx, ly, lw, lh) {
    global SD
    owner := SD.hwnd
    Gui, %name%:New, -Caption +ToolWindow +AlwaysOnTop -DPIScale +Owner%owner% +Hwndwin
    Gui, %name%:Margin, 0, 0
    Gui, %name%:Color, F4F4F5, F4F4F5
    Gui, %name%:Font, s10 c0A0A0A q5, Segoe UI
    w := Round(lw * SD.z), h := Round(lh * SD.z)
    Gui, %name%:Add, Edit, x0 y0 w%w% h%h% -E0x200 %extra% Hwndedit, %value%
    return {name: name, win: win, edit: edit, lx: lx, ly: ly, w: w, h: h}
}

SD_PlaceEdits() {
    global SD
    for i, e in [SD.model, SD.key, SD.base] {
        if (SD.v.web) {
            Gui, % e.name ":Hide"
            continue
        }
        x := SD.x + Round(e.lx * SD.z), y := SD.y + Round(e.ly * SD.z)
        ew := e.w, eh := e.h, nm := e.name
        Gui, % nm ":Show", x%x% y%y% w%ew% h%eh% NA
    }
}

SD_Active() {
    global SD
    if (!SD.hwnd)
        return false
    a := WinExist("A")
    return (a = SD.hwnd || a = SD.model.win || a = SD.key.win || a = SD.base.win)
}

; ---------- animation ----------
; SD_Get returns the animated value for id and sets its target to the given value.
SD_Get(id, target) {
    global SD
    if (!SD.cur.HasKey(id))
        SD.cur[id] := target
    SD.tgt[id] := target
    return SD.cur[id]
}

; Moves every animated value one easing step toward its target. Returns true if anything moved.
SD_Step() {
    global SD
    moved := false
    for id, t in SD.tgt {
        c := SD.cur[id], d := t - c
        if (Abs(d) > 0.003) {
            SD.cur[id] := c + d * 0.3, moved := true
        } else if (d != 0) {
            SD.cur[id] := t, moved := true
        }
    }
    return moved
}

SD_Mix(c1, c2, t) {
    out := 0xFF000000
    for i, sh in [16, 8, 0] {
        a := (c1 >> sh) & 0xFF, b := (c2 >> sh) & 0xFF
        out |= (Round(a + (b - a) * t) & 0xFF) << sh
    }
    return out
}

; ---------- drawing ----------
SD_Box(g, x, y, w, h, r, fill, line := 0) {
    b := Gdip_BrushCreateSolid(fill)
    Gdip_FillRoundedRectangle(g, b, x, y, w, h, r)
    Gdip_DeleteBrush(b)
    if (line) {
        p := Gdip_CreatePen(line, 1)
        Gdip_DrawRoundedRectangle(g, p, x + 0.5, y + 0.5, w - 1, h - 1, r)
        Gdip_DeletePen(p)
    }
}

SD_Text(g, s, x, y, w, h, size := 12.5, color := 0xFF18181B, bold := false, center := false) {
    global SD
    fk := size . "|" . (bold ? 1 : 0)
    if (!SD.fonts.HasKey(fk)) {
        fam := 0, fnt := 0
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", fam)
        DllCall("gdiplus\GdipCreateFont", "Ptr", fam, "Float", size, "Int", bold ? 1 : 0, "Int", 0, "Ptr*", fnt)
        SD.fonts[fk] := {fam: fam, fnt: fnt}
    }
    fmk := center ? "c" : "l"
    if (!SD.fmts.HasKey(fmk)) {
        fmt := 0
        DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", fmt)
        DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", center ? 1 : 0)
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", 1)
        SD.fmts[fmk] := fmt
    }
    br := Gdip_BrushCreateSolid(color)
    VarSetCapacity(rc, 16, 0)
    NumPut(x, rc, 0, "Float"), NumPut(y, rc, 4, "Float"), NumPut(w, rc, 8, "Float"), NumPut(h, rc, 12, "Float")
    DllCall("gdiplus\GdipDrawString", "Ptr", g, "WStr", s, "Int", -1, "Ptr", SD.fonts[fk].fnt, "Ptr", &rc, "Ptr", SD.fmts[fmk], "Ptr", br)
    Gdip_DeleteBrush(br)
}

SD_Toggle(g, id, x, y, on, enabled := true) {
    t := SD_Get(id, on ? 1 : 0)
    c := enabled ? SD_Mix(0xFFD4D4D8, 0xFF0A0A0A, t) : 0xFFEDEDF0
    SD_Box(g, x, y, 40, 22, 11, c)
    SD_Box(g, x + 3 + 18 * t, y + 3, 16, 16, 8, 0xFFFFFFFF)
}

SD_Slider(g, id, cy, val, lo, hi, label, shown) {
    global SD
    SD_Text(g, label, 28, cy - 12, 150, 24)
    kx := 180 + 204 * (val - lo) / (hi - lo)
    SD_Box(g, 180, cy - 2, 204, 4, 2, 0xFFE8E8EC)
    SD_Box(g, 180, cy - 2, Max(4, kx - 180), 4, 2, 0xFF0A0A0A)
    if (SD.hover = id || SD.down = id)
        SD_Box(g, kx - 12, cy - 12, 24, 24, 12, 0x14000000)
    SD_Box(g, kx - 8, cy - 8, 16, 16, 8, 0xFFFFFFFF, 0xFF0A0A0A)
    SD_Box(g, 400, cy - 12, 52, 24, 8, 0xFFF4F4F5)
    SD_Text(g, shown, 400, cy - 12, 52, 24, 11, 0xFF0A0A0A, true, true)
}

SD_Stepper(g, id, x, y, val) {
    global SD
    SD_Box(g, x, y, 128, 28, 8, 0xFFF4F4F5)
    if (SD.hover = id . "1")
        SD_Box(g, x + 2, y + 2, 36, 24, 6, 0xFFE8E8EC)
    if (SD.hover = id . "2")
        SD_Box(g, x + 90, y + 2, 36, 24, 6, 0xFFE8E8EC)
    SD_Text(g, Chr(0x2212), x, y, 40, 28, 14, 0xFF0A0A0A, false, true)
    SD_Text(g, val, x + 40, y, 48, 28, 12.5, 0xFF0A0A0A, true, true)
    SD_Text(g, "+", x + 88, y, 40, 28, 14, 0xFF0A0A0A, false, true)
}

SD_Render() {
    global SD
    if (!SD.hwnd)
        return
    v := SD.v, z := SD.z
    dc := SD.dc
    Gdip_GraphicsFromHDC(dc, g)
    Gdip_SetSmoothingMode(g, 4)
    Gdip_SetTextRenderingHint(g, 5)
    Gdip_GraphicsClear(g, 0xFFFFFFFF)
    DllCall("gdiplus\GdipScaleWorldTransform", "Ptr", g, "Float", z, "Float", z, "Int", 0)

    ; panel
    SD_Box(g, 0, 0, 480, 814, 20, 0xFFFFFFFF, 0xFFE4E4E7)
    SD_Text(g, "Settings", 28, 20, 300, 34, 21, 0xFF0A0A0A, true)
    SD_Text(g, "Changes apply when you save", 28, 50, 300, 20, 11, 0xFF71717A)
    if (SD.hover = "close")
        SD_Box(g, 428, 16, 32, 32, 16, 0xFFF2F2F4)
    SD_Text(g, Chr(0x00D7), 428, 16, 32, 32, 18, 0xFF0A0A0A, false, true)
    for i, y in [84, 298, 462, 744]
        SD_Box(g, 28, y, 424, 1, 0.5, 0xFFE2E2E6)

    SD_Text(g, "Connection", 28, 92, 300, 24, 11.5, 0xFF71717A, true)
    SD_Text(g, "Vision and streaming", 28, 306, 300, 24, 11.5, 0xFF71717A, true)
    SD_Text(g, "Agent and screen reading", 28, 470, 300, 24, 11.5, 0xFF71717A, true)

    ; connection
    SD_Text(g, "Provider", 28, 122, 140, 24)
    SD_Box(g, 180, 120, 272, 28, 8, 0xFFF4F4F5)
    t := SD_Get("seg", v.web ? 1 : 0)
    SD_Box(g, 183 + 138 * t, 123, 134, 22, 6, 0xFF0A0A0A)
    SD_Text(g, "API", 183, 122, 134, 24, 12, SD_Mix(0xFFFFFFFF, 0xFF52525B, t), t < 0.5, true)
    SD_Text(g, "Web", 321, 122, 134, 24, 12, SD_Mix(0xFF52525B, 0xFFFFFFFF, t), t > 0.5, true)
    SD_Text(g, "Model", 28, 156, 140, 24)
    SD_Box(g, 180, 156, 272, 28, 8, v.web ? 0xFFFAFAFA : 0xFFF4F4F5)
    if (v.web)
        SD_Text(g, "GPT-6", 192, 156, 240, 28, 12, 0xFF71717A)
    SD_Text(g, "API key", 28, 192, 140, 24)
    SD_Box(g, 180, 192, 272, 28, 8, v.web ? 0xFFFAFAFA : 0xFFF4F4F5)
    if (v.web)
        SD_Text(g, "Not needed in Web mode", 192, 192, 240, 28, 12, 0xFF71717A)
    else
        SD_Text(g, SD.showKey ? "Hide" : "Show", 400, 192, 52, 28, 11, SD.hover = "eye" ? 0xFF0A0A0A : 0xFF52525B, true, true)
    SD_Text(g, "Base URL", 28, 228, 140, 24)
    SD_Box(g, 180, 228, 272, 28, 8, v.web ? 0xFFFAFAFA : 0xFFF4F4F5)
    if (v.web)
        SD_Text(g, "Not needed in Web mode", 192, 228, 240, 28, 12, 0xFF71717A)
    effortNames := ["none", "minimal", "low", "medium", "high", "xhigh", "max"]
    if (v.web) {
        SD_Text(g, "Reasoning effort", 28, 264, 150, 24)
        SD_Box(g, 180, 264, 272, 28, 8, 0xFFFAFAFA)
        SD_Text(g, "Not needed in Web mode", 192, 264, 240, 28, 12, 0xFF71717A)
    } else
        SD_Slider(g, "reasoning", 278, v.reasoning, 1, 7, "Reasoning effort", effortNames[v.reasoning])

    ; vision
    SD_Text(g, "Live streaming", 28, 334, 250, 24)
    if (v.frames = 1)
        SD_Text(g, "Needs 2 or more frames", 200, 334, 190, 24, 11, 0xFF71717A)
    SD_Toggle(g, "live", 412, 335, v.live && v.frames > 1, v.frames > 1)
    SD_Slider(g, "frames", 378, v.frames, 1, 5, "Max frames", v.frames)
    SD_Slider(g, "fps", 410, v.fps, 1, 10, "Stream rate", v.fps . " FPS")
    SD_Slider(g, "cap", 442, v.cap, 1, 5, "Width", v.cap * 200 . "px")

    ; agent
    SD_Text(g, "Fast mode", 28, 502, 200, 24)
    SD_Toggle(g, "fast", 412, 503, v.fast)
    SD_Text(g, "Execute as you type", 28, 536, 250, 24)
    SD_Toggle(g, "auto", 412, 537, v.auto)
    SD_Slider(g, "words", 582, v.words, 3, 5, "Words per flush", v.words)
    SD_Text(g, "UI depth", 28, 604, 140, 28)
    SD_Stepper(g, "depth", 180, 604, v.depth)
    SD_Text(g, "Element limit", 28, 642, 140, 28)
    SD_Stepper(g, "max", 180, 642, v.max)
    SD_Text(g, "Debug logging", 28, 680, 250, 24)
    SD_Toggle(g, "debug", 412, 681, v.debug)
    SD_Text(g, "Visible Execution", 28, 712, 250, 24)
    SD_Toggle(g, "psvis", 412, 713, v.psvis)

    ; footer
    SD_Box(g, 28, 758, 140, 36, 10, SD.hover = "reset" ? 0xFFF4F4F5 : 0xFFFFFFFF, 0xFFE4E4E7)
    SD_Text(g, "Reset defaults", 28, 758, 140, 36, 12, 0xFF3F3F46, false, true)
    SD_Box(g, 292, 758, 84, 36, 10, SD.hover = "cancel" ? 0xFFF4F4F5 : 0xFFFFFFFF, 0xFFE4E4E7)
    SD_Text(g, "Cancel", 292, 758, 84, 36, 12.5, 0xFF18181B, false, true)
    SD_Box(g, 384, 758, 84, 36, 10, SD.hover = "save" ? 0xFF27272A : 0xFF0A0A0A)
    SD_Text(g, "Save", 384, 758, 84, 36, 12.5, 0xFFFFFFFF, true, true)

    Gdip_DeleteGraphics(g)
    wdc := DllCall("GetDC", "Ptr", SD.hwnd, "Ptr")
    DllCall("BitBlt", "Ptr", wdc, "Int", 0, "Int", 0, "Int", SD.pw, "Int", SD.ph, "Ptr", dc, "Int", 0, "Int", 0, "UInt", 0xCC0020)
    DllCall("ReleaseDC", "Ptr", SD.hwnd, "Ptr", wdc)
}

; WM_PAINT: repaint the opaque window when Windows exposes it
SD_Paint(wParam, lParam, msg, hwnd) {
    global SD, RD
    if (IsObject(RD) && RD.HasKey("hwnd") && hwnd = RD.hwnd) {
        RD_Render()
        DllCall("ValidateRect", "Ptr", hwnd, "Ptr", 0)
    }
    if (SD.hwnd && hwnd = SD.hwnd) {
        SD_Render()
        DllCall("ValidateRect", "Ptr", hwnd, "Ptr", 0)
    }
}

; ---------- input ----------
SD_Mouse(ByRef x, ByRef y) {
    global SD
    UI_GetCursor(cx, cy)
    x := (cx - SD.x) / SD.z, y := (cy - SD.y) / SD.z
}

SD_In(x, y, bx, by, bw, bh) {
    return x >= bx && x < bx + bw && y >= by && y < by + bh
}

SD_Hit(x, y) {
    global SD
    for id, r in {close: [428,16,32,32], mode1: [183,123,134,22], mode2: [321,123,134,22], eye: [400,192,52,28]
        , live: [412,335,40,22], frames: [176,366,212,24], fps: [176,398,212,24], cap: [176,430,212,24]
        , reasoning: [176,266,212,24], fast: [412,503,40,22], auto: [412,537,40,22], words: [176,570,212,24]
        , depth1: [180,604,40,28], depth2: [268,604,40,28], max1: [180,642,40,28], max2: [268,642,40,28]
        , debug: [412,681,40,22]
        , psvis: [412,713,40,22], reset: [28,758,140,36], cancel: [292,758,84,36], save: [384,758,84,36]}
        if (SD_In(x, y, r*))
            return id
    return ""
}

SD_Down(wParam, lParam, msg, hwnd) {
    global SD, RD
    if (IsObject(RD) && RD.HasKey("hwnd") && hwnd = RD.hwnd) {
        RD_Down()
        return
    }
    if (!SD.hwnd || hwnd != SD.hwnd)
        return
    SD_Mouse(x, y)
    id := SD_Hit(x, y), v := SD.v
    if (id = "close" || id = "cancel")
        SetTimer, SDClose, -1
    else if (id = "save")
        SetTimer, SDSave, -1
    else if (id = "reset")
        SetTimer, SDReset, -1
    else if (id = "mode1" || id = "mode2")
        SD_SetMode(id = "mode2")
    else if (id = "eye" && !v.web) {
        SD.showKey := !SD.showKey
        SendMessage, 0xCC, % (SD.showKey ? 0 : 0x25CF), 0,, % "ahk_id " SD.key.edit
        WinSet, Redraw,, % "ahk_id " SD.key.edit
    }     else if (id = "fast" || id = "auto" || id = "debug" || id = "psvis" || (id = "live" && v.frames > 1))
        v[id] := !v[id]
    else if (id = "depth1" || id = "depth2")
        v.depth := Max(1, Min(40, v.depth + (id = "depth2" ? 1 : -1)))
    else if (id = "max1" || id = "max2")
        v.max := Max(50, Min(5000, v.max + (id = "max2" ? 50 : -50)))
    else if (id = "frames" || id = "fps" || id = "cap" || id = "words" || (id = "reasoning" && !v.web))
        SD.down := id
    SD_Render()
    return 0
}

SD_Tick() {
    global SD
    if (!SD.hwnd)
        return
    dirty := false
    if (SD.down != "" && !GetKeyState("LButton", "P"))
        SD.down := ""
    SD_Mouse(x, y)
    if (SD.down != "") {
        id := SD.down
        r := {frames: [1,5], fps: [1,10], cap: [1,5], words: [3,5], reasoning: [1,7]}[id]
        n := Round(r[1] + Max(0, Min(1, (x - 180) / 204)) * (r[2] - r[1]))
        if (n != SD.v[id]) {
            SD.v[id] := n
            dirty := true
        }
    } else {
        MouseGetPos,,, over
        h := over = SD.hwnd ? SD_Hit(x, y) : ""
        if (h != SD.hover) {
            SD.hover := h
            dirty := true
        }
    }
    if (SD_Step())
        dirty := true
    if (dirty)
        SD_Render()
}

SD_SetMode(web) {
    global SD
    if (web && !FileExist("C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe") && !FileExist("C:\Program Files\Microsoft\Edge\Application\msedge.exe")) {
        MsgBox, 4, Microsoft Edge needed, Microsoft Edge was not found. Install it now from microsoft.com?
        IfMsgBox Yes
            Run, https://www.microsoft.com/edge
        return
    }
    SD.v.web := web
    SD_PlaceEdits()
}

; ---------- actions ----------
SD_Close() {
    global SD
    SetTimer, SDTick, Off
    Gui, SDModel:Destroy
    Gui, SDKey:Destroy
    Gui, SDBase:Destroy
    Gui, SDWin:Destroy
    if (!IsObject(SD))
        SD := {}
    if (SD.HasKey("dc") && SD.dc) {
        DllCall("SelectObject", "Ptr", SD.dc, "Ptr", SD.old, "Ptr")
        DllCall("DeleteObject", "Ptr", SD.hbm)
        DllCall("DeleteDC", "Ptr", SD.dc)
    }
    if (SD.HasKey("fonts"))
        for k, f in SD.fonts {
            DllCall("gdiplus\GdipDeleteFont", "Ptr", f.fnt)
            DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", f.fam)
        }
    if (SD.HasKey("fmts"))
        for k, fm in SD.fmts
            DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", fm)
    SD := {}
}

SD_Reset() {
    global SD
    v := SD.v
    v.web := false, v.live := true, v.frames := 5, v.fps := 2, v.cap := 3
    v.fast := false, v.auto := true, v.words := 5, v.depth := 12, v.max := 400
    v.debug := false, v.reasoning := 1, v.psvis := false
    ControlSetText,, qwen/qwen3.8-27b, % "ahk_id " SD.model.edit
    ControlSetText,, https://api.groq.com/openai/v1, % "ahk_id " SD.base.edit
    SD_Save()
}

SD_Save() {
    global SD, API_KEY, API_MODEL, API_VISION_MODEL, API_BASE_URL, g_WebViewMode, FAST_MODE, g_AutoFlush
    global g_SetFrames, g_SetFps, g_SetLive, g_SetWords, g_SetUiaDepth, g_SetUiaCap, g_SetCapPx, g_SetCapIdx
    global g_SetDebug, g_SetReasoningEffort
    global g_SetFile, g_SetFileDir
    if (!SD.hwnd)
        return
    v := SD.v
    ControlGetText, model,, % "ahk_id " SD.model.edit
    ControlGetText, key,, % "ahk_id " SD.key.edit
    ControlGetText, base,, % "ahk_id " SD.base.edit
    global g_PsVisible
    wasWeb := g_WebViewMode, wasFast := FAST_MODE, wasPs := g_PsVisible
    g_WebViewMode := v.web
    needRestart := (wasWeb != g_WebViewMode)   ; Provider change: the ChatGPT session is set up at launch
    if (!v.web) {
        if (Trim(model) != "")
            API_MODEL := Trim(model), API_VISION_MODEL := Trim(model)
        if (Trim(key) != "")
            API_KEY := Trim(key)
        if (Trim(base) != "")
            API_BASE_URL := RegExReplace(Trim(base), "/+$")
    }
    FAST_MODE := !!v.fast, g_AutoFlush := !!v.auto
    fastChanged := (wasFast != FAST_MODE)
    g_SetLive := (v.live && v.frames > 1), g_SetFrames := v.frames, g_SetFps := v.fps, g_SetWords := v.words
    g_SetUiaDepth := v.depth, g_SetUiaCap := v.max, g_SetCapIdx := v.cap, g_SetCapPx := v.cap * 200
    g_SetDebug := !!v.debug
    g_PsVisible := !!v.psvis, psChanged := (wasPs != g_PsVisible)
    effortLevels := ["none", "minimal", "low", "medium", "high", "xhigh", "max"]
    g_SetReasoningEffort := effortLevels[v.reasoning]
    if (!g_SetDebug) {
        FileDelete, %A_ScriptDir%\api_debug.log
        FileDelete, %A_ScriptDir%\skydive_keys.log
        FileDelete, %A_ScriptDir%\ocr_debug.txt
        FileDelete, %A_ScriptDir%\skydive_last_vision.jpg
    }
    FileCreateDir, %g_SetFileDir%
    for name, val in {Mode: v.web ? "Web" : "API", Model: API_MODEL, Key: API_KEY, BaseUrl: API_BASE_URL, Live: g_SetLive
        , MaxFrames: g_SetFrames, Fps: g_SetFps, Fast: FAST_MODE, AutoFlush: g_AutoFlush, Words: g_SetWords
        , UiaDepth: g_SetUiaDepth, UiaCap: g_SetUiaCap, CaptureIndex: g_SetCapIdx
        , Debug: g_SetDebug, ReasoningEffort: g_SetReasoningEffort, VisiblePs: g_PsVisible}
        IniWrite, %val%, %g_SetFile%, Settings, %name%
    SD_Close()
    if (needRestart || fastChanged || psChanged)
        Restart_Prompt(needRestart ? "Provider" : fastChanged ? "Fast mode" : "Visible Execution")
    else
        UI_ShowToast("Settings saved", 1500, "idle")
}

SDTick:
    SD_Tick()
return
SDClose:
    SD_Close()
return
SDSave:
    SD_Save()
return
SDReset:
    SD_Reset()
return
SDEsc:
    SD_Close()
return
SDEnter:
    SD_Save()
return

; ---------- restart dialog (drawn like the settings window) ----------
Restart_Prompt(what) {
    global RD
    Restart_Close()
    z := Min(A_ScreenDPI / 96, (A_ScreenHeight - 48) / 180)
    RD := {z: z, pw: Round(380 * z), ph: Round(180 * z), hover: "", what: what, fonts: {}, fmts: {}}
    RD.x := (A_ScreenWidth - RD.pw) // 2, RD.y := (A_ScreenHeight - RD.ph) // 2
    RD.hbm := CreateDIBSection(RD.pw, RD.ph)
    RD.dc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    RD.old := DllCall("SelectObject", "Ptr", RD.dc, "Ptr", RD.hbm, "Ptr")
    Gui, RestartDlg:New, -Caption +ToolWindow +AlwaysOnTop -DPIScale +Hwndh, Restart Skydive
    RD.hwnd := h
    Gui, RestartDlg:Color, FFFFFF
    rx := RD.x, ry := RD.y, rw := RD.pw, rh := RD.ph, rr := Round(24 * z), hw := RD.hwnd
    Gui, RestartDlg:Show, x%rx% y%ry% w%rw% h%rh%
    WinSet, Region, 0-0 w%rw% h%rh% R%rr%-%rr%, ahk_id %hw%
    OnMessage(0x201, Func("SD_Down"))   ; SD_Down routes clicks to the restart dialog
    OnMessage(0x0F, Func("SD_Paint"))
    RD_Render()
    SetTimer, RDTick, 16
}

Restart_Close() {
    global RD
    if (!IsObject(RD) || !RD.HasKey("hwnd"))
        return
    SetTimer, RDTick, Off
    Gui, RestartDlg:Destroy
    DllCall("SelectObject", "Ptr", RD.dc, "Ptr", RD.old, "Ptr")
    DllCall("DeleteObject", "Ptr", RD.hbm)
    DllCall("DeleteDC", "Ptr", RD.dc)
    for k, f in RD.fonts {
        DllCall("gdiplus\GdipDeleteFont", "Ptr", f.fnt)
        DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", f.fam)
    }
    for k, fm in RD.fmts
        DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", fm)
    RD := {}
}

Restart_Do() {
    Restart_Close()
    if (A_IsCompiled)
        Run, "%A_ScriptFullPath%"
    else
        Run, "%A_AhkPath%" "%A_ScriptFullPath%"
    ExitApp
}

RD_Text(g, s, x, y, w, h, size := 12.5, color := 0xFF18181B, bold := false, center := false) {
    global RD
    fk := size . "|" . (bold ? 1 : 0)
    if (!RD.fonts.HasKey(fk)) {
        fam := 0, fnt := 0
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", fam)
        DllCall("gdiplus\GdipCreateFont", "Ptr", fam, "Float", size, "Int", bold ? 1 : 0, "Int", 0, "Ptr*", fnt)
        RD.fonts[fk] := {fam: fam, fnt: fnt}
    }
    fmk := center ? "c" : "l"
    if (!RD.fmts.HasKey(fmk)) {
        fmt := 0
        DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", fmt)
        DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", center ? 1 : 0)
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", center ? 1 : 0)
        RD.fmts[fmk] := fmt
    }
    br := Gdip_BrushCreateSolid(color)
    VarSetCapacity(rc, 16, 0)
    NumPut(x, rc, 0, "Float"), NumPut(y, rc, 4, "Float"), NumPut(w, rc, 8, "Float"), NumPut(h, rc, 12, "Float")
    DllCall("gdiplus\GdipDrawString", "Ptr", g, "WStr", s, "Int", -1, "Ptr", RD.fonts[fk].fnt, "Ptr", &rc, "Ptr", RD.fmts[fmk], "Ptr", br)
    Gdip_DeleteBrush(br)
}

RD_Render() {
    global RD
    if (!IsObject(RD) || !RD.HasKey("hwnd"))
        return
    z := RD.z
    g := 0
    Gdip_GraphicsFromHDC(RD.dc, g)
    Gdip_SetSmoothingMode(g, 4)
    Gdip_SetTextRenderingHint(g, 5)
    Gdip_GraphicsClear(g, 0xFFFFFFFF)
    DllCall("gdiplus\GdipScaleWorldTransform", "Ptr", g, "Float", z, "Float", z, "Int", 0)

    SD_Box(g, 0, 0, 380, 180, 12, 0xFFFFFFFF, 0xFFE4E4E7)
    RD_Text(g, "Restart to apply changes", 28, 22, 330, 30, 17, 0xFF0A0A0A, true)
    RD_Text(g, "The " . RD.what . " setting only takes effect after Skydive restarts.", 28, 58, 330, 44, 11, 0xFF71717A)
    SD_Box(g, 176, 124, 92, 36, 10, RD.hover = "later" ? 0xFF27272A : 0xFF0A0A0A)
    RD_Text(g, "Later", 176, 124, 92, 36, 12.5, 0xFFFFFFFF, true, true)
    SD_Box(g, 276, 124, 92, 36, 10, RD.hover = "restart" ? 0xFFF4F4F5 : 0xFFFFFFFF, 0xFFE4E4E7)
    RD_Text(g, "Restart now", 276, 124, 92, 36, 12.5, 0xFF18181B, false, true)

    Gdip_DeleteGraphics(g)
    wdc := DllCall("GetDC", "Ptr", RD.hwnd, "Ptr")
    DllCall("BitBlt", "Ptr", wdc, "Int", 0, "Int", 0, "Int", RD.pw, "Int", RD.ph, "Ptr", RD.dc, "Int", 0, "Int", 0, "UInt", 0xCC0020)
    DllCall("ReleaseDC", "Ptr", RD.hwnd, "Ptr", wdc)
}

RD_Hover() {
    global RD
    if (!IsObject(RD) || !RD.HasKey("hwnd"))
        return
    UI_GetCursor(cx, cy)
    x := (cx - RD.x) / RD.z, y := (cy - RD.y) / RD.z
    MouseGetPos,,, over
    h := ""
    if (over = RD.hwnd) {
        if (SD_In(x, y, 176, 124, 92, 36))
            h := "later"
        else if (SD_In(x, y, 276, 124, 92, 36))
            h := "restart"
    }
    if (h != RD.hover) {
        RD.hover := h
        RD_Render()
    }
}

RD_Down() {
    global RD
    UI_GetCursor(cx, cy)
    x := (cx - RD.x) / RD.z, y := (cy - RD.y) / RD.z
    if (SD_In(x, y, 176, 124, 92, 36))
        SetTimer, RDLater, -1
    else if (SD_In(x, y, 276, 124, 92, 36))
        SetTimer, RDRestart, -1
}

RDTick:
    RD_Hover()
return

RDLater:
    Restart_Close()
    UI_ShowToast("Restart to apply the change", 3000, "idle")
return

RDRestart:
    Restart_Do()
return

Settings_Load() {
    global g_SetFile, API_KEY, API_MODEL, API_VISION_MODEL, API_BASE_URL, g_WebViewMode, FAST_MODE, g_AutoFlush
    global g_SetFrames, g_SetFps, g_SetLive, g_SetWords, g_SetUiaDepth, g_SetUiaCap, g_SetCapPx, g_SetCapIdx
    global g_SetDebug, g_SetReasoningEffort
    global g_PsVisible
    Settings_Defaults()
    if (!FileExist(g_SetFile))
        return
    IniRead, v, %g_SetFile%, Settings, Mode, Web
    g_WebViewMode := (v = "Web")
    IniRead, v, %g_SetFile%, Settings, Model, %API_MODEL%
    API_MODEL := v, API_VISION_MODEL := v
    IniRead, v, %g_SetFile%, Settings, Key, %API_KEY%
    if (v != "")
        API_KEY := v
    IniRead, v, %g_SetFile%, Settings, BaseUrl, %API_BASE_URL%
    if (v != "")
        API_BASE_URL := v
    IniRead, v, %g_SetFile%, Settings, Live, 1
    g_SetLive := (v = 1)
    IniRead, g_SetFrames, %g_SetFile%, Settings, MaxFrames, 5
    IniRead, g_SetFps, %g_SetFile%, Settings, Fps, 2
    IniRead, v, %g_SetFile%, Settings, Fast, 0
    FAST_MODE := (v = 1)
    IniRead, v, %g_SetFile%, Settings, AutoFlush, 1
    g_AutoFlush := (v = 1)
    IniRead, g_SetWords, %g_SetFile%, Settings, Words, 5
    IniRead, g_SetUiaDepth, %g_SetFile%, Settings, UiaDepth, 12
    IniRead, g_SetUiaCap, %g_SetFile%, Settings, UiaCap, 400
    IniRead, g_SetCapIdx, %g_SetFile%, Settings, CaptureIndex, 3
    g_SetCapPx := [200, 400, 600, 800, 1000][g_SetCapIdx]
    IniRead, v, %g_SetFile%, Settings, Debug, 0
    g_SetDebug := (v = 1)
    IniRead, v, %g_SetFile%, Settings, VisiblePs, 0
    g_PsVisible := (v = 1)
    IniRead, g_SetReasoningEffort, %g_SetFile%, Settings, ReasoningEffort, none
    effortLevels := ["none", "minimal", "low", "medium", "high", "xhigh", "max"]
    effortValid := false
    for i, effort in effortLevels
        if (g_SetReasoningEffort = effort)
            effortValid := true
    if (!effortValid)
        g_SetReasoningEffort := "none"
}

Chat_Flush(final := true) {
    Critical   ; no interruption until g_Buf is cleared (fixes Enter racing the partial flush -> double send)
    global g_Partial, g_Buf, g_Queue, g_AgentBusy, g_Goal, hCmd, g_PartialInFlight, g_SentLen
    global g_Loading
    if (g_Loading)
        return   ; text stays in the pill and goes out once loaded
    global g_Hook, g_SetDebug
    if (final && g_SetDebug && IsObject(g_Hook)) {   ; key-drop diagnosis: what the hook saw vs what the pill kept
        seen := g_Hook.Input
        FileAppend, % "hook=[" . seen . "]`npill=[" . g_Buf . "]`n`n", %A_ScriptDir%\skydive_keys.log, UTF-8
    }
    if (!final && InStr(g_Buf, "/"))
        return   ; slash commands are never partially sent
    if (final && RegExMatch(Trim(g_Buf), "i)^/settings$")) {
        g_Buf := "", g_SentLen := 0
        UI_HideCmdBar()
        Settings_Open()
        return
    }
    g_SentLen := Min(g_SentLen, StrLen(g_Buf))
    part := Trim(SubStr(g_Buf, g_SentLen + 1), " `t`r`n")
    if (part = "") {
        if (final) {
            g_Partial := false, g_Buf := "", g_SentLen := 0
            Chat_Show()
        }
        return
    }
    ; one partial at a time: hold the text until the AI has answered the last partial (DO: WAIT or any reply)
    if (!final && g_PartialInFlight)
        return
    if (!final)
        g_PartialInFlight := true
    global g_SelAll
    global g_SentTick
    g_SentTick := A_TickCount
    g_SelAll := false, g_Partial := !final
    if (final)
        g_Buf := "", g_SentLen := 0
    else
        Ghost_Start(part), g_Buf := "", g_SentLen := 0
    Critical, Off   ; state is committed; let timers/keys run during the fade
    Loop, % final ? 5 : 0 {   ; fade the sent text out
        a := 255 - A_Index * 51
        WinSet, TransColor, F8FAFC %a%, ahk_id %hCmd%
        Sleep, 20
    }
    g_ShowPending := false
    SetTimer, Chat_ShowFlush, Off
    if (final)
        WinSet, TransColor, F8FAFC 255, ahk_id %hCmd%
    Chat_Show()
    if (RegExMatch(part, "i)^stop[.!]*$")) {
        Agent_Stop("Stopped")
    } else if (g_AgentBusy) {
        g_Queue.Push(part . (final ? "" : " (still typing)"))
    } else {
        g_AgentBusy := true, g_Goal := part . (final ? "" : " (still typing)")
        SetTimer, Chat_Run, -10
    }
    if (final)
        Chat_Collapse()
    Chat_Redraw()
}

; sent partial fades out; new text starts after it and eases left into the freed space
Ghost_Start(text) {
    global g_Ghost, g_GhostT, g_GhostW, hCmdEdit
    hdc := DllCall("GetDC", "Ptr", hCmdEdit, "Ptr")
    font := DllCall("SendMessage", "Ptr", hCmdEdit, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")   ; WM_GETFONT
    old := DllCall("SelectObject", "Ptr", hdc, "Ptr", font, "Ptr")
    VarSetCapacity(sz, 8, 0)
    str := text . " "
    DllCall("GetTextExtentPoint32W", "Ptr", hdc, "WStr", str, "Int", StrLen(str), "Ptr", &sz)
    DllCall("SelectObject", "Ptr", hdc, "Ptr", old)
    DllCall("ReleaseDC", "Ptr", hCmdEdit, "Ptr", hdc)
    g_Ghost := text, g_GhostT := A_TickCount
    g_GhostW := Min(NumGet(sz, 0, "Int"), Round(330 * A_ScreenDPI / 96))
    Ghost_Place(g_GhostW)
    SetTimer, Ghost_Tick, 15
}

Ghost_Place(px) {
    global g_CmdW, g_GhostOff
    g_GhostOff := Min(Round(px * 96 / A_ScreenDPI), (g_CmdW - 60) // 2)
}

Chat_Drain() {
    global g_Queue
    out := ""
    for i, part in g_Queue
        out .= "`nUser (new): " . part
    g_Queue := []
    return out
}

; broker: never type over held modifiers, never fight the user's mouse
Chat_Gate(cmd) {
    global g_Abort
    while (!g_Abort && (GetKeyState("Shift", "P") || GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P")))
        Agent_Sleep(30)
    if (!RegExMatch(cmd, "i)^(click|dclick|rclick|mclick|xy|dxy|rxy|drag|hover|scroll|hscroll|look)\b"))
        return true
    return true
}

Chat_Tick:
    idle := A_TickCount - g_KeyTick
    g_SentLen := Min(g_SentLen, StrLen(g_Buf))
    rest := SubStr(g_Buf, g_SentLen + 1)
    if (Trim(rest) = "") {
        if (g_SentTick && g_Buf = "" && A_TickCount - Max(g_SentTick, g_KeyTick) > 4000) {
            g_SentTick := 0
            UI_HideCmdBar()
            return
        }
        if (g_Partial && idle > 1800)
            g_Partial := false
        if (g_SentLen && idle > 1800) {   ; finished: clear the already-sent text
            g_Buf := "", g_SentLen := 0
            Chat_Show()
        }
        return
    }
    if (!g_AutoFlush || InStr(g_Buf, "/"))
        return   ; no timer flushes mid-sentence, and none while a slash command is typed; only Enter / Ctrl+Enter send
    if (g_Hold)
        return
    words := StrSplit(Trim(RegExReplace(rest, "\s+", " ")), " ").Length()
    hanging := RegExMatch(rest, "i)\b(and|the|to|a|my)\s*$")
    if (RegExMatch(rest, "i)^\s*stop\s*$")) {
        if (idle > 600)
            Chat_Flush()
    } else if (!hanging && idle > 1800)
        Chat_Flush()
    else if (RegExMatch(rest, "\s$") && ((words >= g_SetWords && !hanging && idle > 300) || words >= 8))
        Chat_Flush(false)
return

Pause_Hide:
    if (g_Paused && Trim(g_Buf) = "")
        UI_HideCmdBar()
return

Ghost_Tick:
    p := (A_TickCount - g_GhostT) / 580
    if (p >= 1) {
        p := 1, g_Ghost := ""
        SetTimer, Ghost_Tick, Off
    }
    q := Max(0, (p - 0.35) / 0.65)   ; fade first, then glide
    Ghost_Place(g_GhostW * (1 - q) ** 3)
    Chat_Redraw()
return

Chat_Close:
    UI_HideCmdBar()
return

Cmd_Backdrop:
    if (g_CmdOpen && g_CmdAlpha > 0 && A_TickCount - g_KeyTick > 300)
        UI_RenderCmdBg(g_CmdX, g_CmdY, g_CmdW, g_CmdH)
return

Chat_Run:
    Loop {
        g_AgentState := "thinking"
        g_ShowDots := !g_Partial
        UI_RenderOrb()
        if (g_ShowDots)
            UI_RenderThinkingDots()
        Agent_Run(g_Goal)
        if (!g_Queue.Length())
            break
        ; A finished or stopped prompt is never sent again. Only an unfinished sentence is carried forward.
        g_Goal := (!g_Abort && InStr(g_Goal, "(still typing)")) ? g_Goal . Chat_Drain() : LTrim(Chat_Drain(), "`n")
    }
    g_AgentBusy := false
    if (g_CmdOpen)
        Chat_Redraw()
return

; Abortable sleep that keeps the UI animating
Agent_Sleep(ms) {
    global g_Abort
    end := A_TickCount + ms
    while (!g_Abort && A_TickCount < end) {
        UI_PumpTick()
        Sleep, 10
    }
}

; ============================== VOICE MODE ==================================
Voice_Start() {
    global
    local fmt, i, hs
    if (g_VoiceOn)
        return
    VarSetCapacity(fmt, 18, 0)
    NumPut(1, fmt, 0, "UShort"), NumPut(1, fmt, 2, "UShort"), NumPut(16000, fmt, 4, "UInt")
    NumPut(32000, fmt, 8, "UInt"), NumPut(2, fmt, 12, "UShort"), NumPut(16, fmt, 14, "UShort")
    g_WaveIn := 0
    if DllCall("winmm\waveInOpen", "Ptr*", g_WaveIn, "UInt", 0xFFFFFFFF, "Ptr", &fmt, "Ptr", 0, "Ptr", 0, "UInt", 0) {
        UI_ShowMicPopover("No microphone available", 3000)
        return
    }
    hs := A_PtrSize = 8 ? 48 : 32
    Loop, 8 {
        i := A_Index - 1
        VarSetCapacity(g_WaveData%i%, 3200, 0), VarSetCapacity(g_WaveHdr%i%, hs, 0)
        NumPut(&g_WaveData%i%, g_WaveHdr%i%, 0, "Ptr"), NumPut(3200, g_WaveHdr%i%, A_PtrSize, "UInt")
        DllCall("winmm\waveInPrepareHeader", "Ptr", g_WaveIn, "Ptr", &g_WaveHdr%i%, "UInt", hs)
        DllCall("winmm\waveInAddBuffer", "Ptr", g_WaveIn, "Ptr", &g_WaveHdr%i%, "UInt", hs)
    }
    g_Noise := 150, g_WaveNext := 0, g_VoiceQueue := []
    try {   ; Windows' built-in offline dictation (SAPI), no window of its own
        g_Reco := ComObjCreate("SAPI.SpInProcRecognizer")
        g_Reco.AudioInput := g_Reco.GetAudioInputs().Item(0)
        g_RecoCtx := g_Reco.CreateRecoContext()
        g_Grammar := g_RecoCtx.CreateGrammar()
        g_Grammar.DictationLoad()
        g_RecoCtx.EventInterests := 16 | 32 | 512   ; final, interim, rejected
        g_VoiceSent := 0, g_VoiceSentTick := 0
        ComObjConnect(g_RecoCtx, "Voice_On")
        g_Grammar.DictationSetState(1)
    } catch {
        g_Grammar := "", g_RecoCtx := "", g_Reco := ""
        DllCall("winmm\\waveInClose", "Ptr", g_WaveIn)
        UI_ShowMicPopover("Set up Windows speech recognition first", 4000)
        return
    }
    if (!hVoice) {
        Gui, Voice:New, +AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x80000 +E0x08000000 +HwndhVoice
        UI_ExcludeFromCapture(hVoice)
        OnMessage(0x201, Func("Voice_Down"), -1)
    }
    g_VoiceOn := true
    DllCall("winmm\waveInStart", "Ptr", g_WaveIn)
    UI_HideCmdBar()
    Voice_Draw()
    SetTimer, Voice_Tick, 40
}

Voice_Stop() {
    global
    local i, hs
    if (!g_VoiceOn)
        return
    g_VoiceOn := false, g_VoiceLevel := 0.0
    SetTimer, Voice_Tick, Off
    DllCall("winmm\waveInReset", "Ptr", g_WaveIn)
    hs := A_PtrSize = 8 ? 48 : 32
    Loop, 8 {
        i := A_Index - 1
        DllCall("winmm\waveInUnprepareHeader", "Ptr", g_WaveIn, "Ptr", &g_WaveHdr%i%, "UInt", hs)
    }
    DllCall("winmm\waveInClose", "Ptr", g_WaveIn)
    try g_Grammar.DictationSetState(0)
    ComObjConnect(g_RecoCtx)
    g_Grammar := "", g_RecoCtx := "", g_Reco := "", g_VoiceQueue := []
    Gui, Voice:Hide
}

Voice_Down(wParam, lParam, msg, hwnd) {
    global hVoice
    if (hwnd != hVoice)
        return
    if ((lParam & 0xFFFF) >= 112)   ; stop button
        Voice_Stop()
    return 0
}

Voice_Draw() {
    global hVoice, g_OrbX, g_OrbY, g_OrbSize
    w := 156, h := 44
    hbm := CreateDIBSection(w, h)
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    old := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
    Gdip_GraphicsFromHDC(hdc, g)
    Gdip_SetSmoothingMode(g, 4)
    Gdip_SetTextRenderingHint(g, 4)
    b := Gdip_BrushCreateSolid(0xF7F8FAFC)
    Gdip_FillRoundedRectangle(g, b, 1, 1, w - 2, h - 2, 21)
    Gdip_DeleteBrush(b)
    Gdip_DrawText(g, "Listening", 18, 0, 92, h, "Segoe UI", 12.5, 0xFF111827, false, true)
    b := Gdip_BrushCreateSolid(0xFF000000)
    Gdip_FillEllipse(g, b, w - 40, 6, 32, 32)
    Gdip_DeleteBrush(b)
    b := Gdip_BrushCreateSolid(0xFFFFFFFF)
    Gdip_FillRoundedRectangle(g, b, w - 29, 17, 10, 10, 2)
    Gdip_DeleteBrush(b)
    Gui, Voice:Show, NA w%w% h%h%
    UpdateLayeredWindow(hVoice, hdc, g_OrbX + (g_OrbSize - w) // 2, g_OrbY + g_OrbSize - 18, w, h)
    Gdip_DeleteGraphics(g)
    DllCall("SelectObject", "Ptr", hdc, "Ptr", old)
    DllCall("DeleteObject", "Ptr", hbm)
    DllCall("DeleteDC", "Ptr", hdc)
}

Voice_Tick:
    Voice_Poll()
return

Voice_Poll() {
    global
    local i, hs, p, n, sum, v, rms, show, key, item
    static shown := "", pos := ""
    hs := A_PtrSize = 8 ? 48 : 32
    Loop, 8 {
        i := g_WaveNext
        if !(NumGet(g_WaveHdr%i%, A_PtrSize = 8 ? 24 : 16, "UInt") & 1)
            break
        n := NumGet(g_WaveHdr%i%, A_PtrSize = 8 ? 12 : 8, "UInt"), p := &g_WaveData%i%, sum := 0
        Loop, % n // 8 {   ; every 4th sample is enough for a level
            v := NumGet(p + (A_Index - 1) * 8, 0, "Short")
            sum += v * v
        }
        rms := n >= 8 ? Sqrt(sum / (n // 8)) : 0
        g_VoiceLevel := Min(1.0, Max(0, rms - g_Noise * 1.5) / 4000)
        if (rms < g_Noise * 3)
            g_Noise := g_Noise * 0.95 + rms * 0.05
        DllCall("winmm\waveInAddBuffer", "Ptr", g_WaveIn, "Ptr", &g_WaveHdr%i%, "UInt", hs)
        g_WaveNext := Mod(i + 1, 8)
    }
    while (g_VoiceQueue.Length())
    {
        item := g_VoiceQueue.RemoveAt(1)
        Voice_Submit(item[1], item[2])
    }
    if (!g_VoiceOn)
        return
    show := !g_Running && !g_CmdOpen && g_AgentState = "idle"
    key := g_OrbX . "," . g_OrbY
    if (show && (shown != true || pos != key))
        Voice_Draw()
    else if (!show)
        Gui, Voice:Hide
    shown := show, pos := key
}

; SAPI event: only queue here; Voice_Poll submits outside the COM callback
Voice_OnRecognition(StreamNumber, StreamPosition, RecognitionType, Result) {
    global g_VoiceQueue, g_VoiceSent
    info := Result.PhraseInfo
    if (info.Rule.Confidence >= 0) {   ; drop low-confidence noise
        words := StrSplit(Trim(info.GetText()), " ")
        g_VoiceQueue.Push([Voice_Words(words, g_VoiceSent + 1, words.Length()), false])
    }
    g_VoiceSent := 0
}

; interim text: send stable words while the person is still talking
Voice_OnHypothesis(StreamNumber, StreamPosition, Result) {
    global g_VoiceQueue, g_VoiceSent, g_VoiceSentTick, g_AutoFlush, g_SetWords
    if (!g_AutoFlush || A_TickCount - g_VoiceSentTick < 1500)
        return
    words := StrSplit(Trim(Result.PhraseInfo.GetText()), " ")
    stable := words.Length() - 1   ; the newest word is still likely to change
    if (stable - g_VoiceSent < Max(2, g_SetWords))
        return
    g_VoiceQueue.Push([Voice_Words(words, g_VoiceSent + 1, stable), true])
    g_VoiceSent := stable, g_VoiceSentTick := A_TickCount
}

Voice_OnFalseRecognition(StreamNumber, StreamPosition, Result) {
    global g_VoiceSent := 0
}

Voice_Words(words, from, to) {
    out := ""
    Loop, % to - from + 1
        out .= words[from + A_Index - 1] . " "
    return Trim(out)
}

Voice_Submit(text, partial := false) {
    global g_AgentBusy, g_Goal, g_Queue, g_TargetHwnd, g_Partial
    g_Partial := partial
    if (text = "")
        return
    if (!partial && RegExMatch(text, "i)^stop[.!]*$")) {
        Agent_Stop("Stopped")
        return
    }
    if (partial)
        text .= " (still speaking)"
    if (g_AgentBusy) {
        g_Queue.Push(text)
        return
    }
    act := WinExist("A")
    if (act && !Skydive_IsOwn(act))
        g_TargetHwnd := act
    g_AgentBusy := true, g_Goal := text
    SetTimer, Chat_Run, -10
    Chat_Collapse()
}

; True when the cursor is on the visible web view's close button.
WebView_OverClose() {
    global EDGE_HWND, EDGE_VISIBLE
    if (!EDGE_VISIBLE || !EDGE_HWND)
        return false
    VarSetCapacity(pt, 8, 0)
    DllCall("GetCursorPos", "Ptr", &pt)
    if (DllCall("GetAncestor", "Ptr", DllCall("WindowFromPoint", "Int64", NumGet(pt, 0, "Int64"), "Ptr"), "UInt", 2, "Ptr") != EDGE_HWND)
        return false
    lp := (NumGet(pt, 0, "Int") & 0xFFFF) | ((NumGet(pt, 4, "Int") & 0xFFFF) << 16)
    hit := 0
    DllCall("SendMessageTimeout", "Ptr", EDGE_HWND, "UInt", 0x84, "Ptr", 0, "Ptr", lp, "UInt", 2, "UInt", 100, "Ptr*", hit)
    return hit = 20   ; HTCLOSE
}

; Pill text is hidden from capture only while a task runs; user screenshots see it otherwise.
UI_SyncPillCapture() {
    global hCmd, g_Running
    static last := 0
    want := g_Running ? 0x11 : 0
    if (!hCmd || want = last)
        return
    last := want
    DllCall("SetWindowDisplayAffinity", "Ptr", hCmd, "UInt", want)
    DllCall("dwmapi\DwmFlush")
}
