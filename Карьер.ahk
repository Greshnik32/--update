#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All
#UseHook
#Include lib\Common.ahk

; @icon: ⛏️
; @name: Карьер
; @window: ⛏️ Карьер
; @desc: E старт/стоп · бот жмёт E/У · F10 скрыть · F2 выход
; @version: 2.1.1
; @update_url: https://raw.githubusercontent.com/Greshnik32/--update/refs/heads/main/updates.txt

; ============================================================
;  Авто-элевация
; ============================================================
if !A_IsAdmin {
    try {
        Run('*RunAs "' A_ScriptFullPath '"')
        ExitApp()
    } catch {
        MsgBox(
            "Скрипт запущен без прав администратора.`n`n"
            "Если игра тоже запущена от админа, нажатия E/F10/F2 НЕ будут "
            "доходить до бота.`n`nРекомендуется перезапустить от имени "
            "администратора.", "Карьер — предупреждение", "Icon!")
    }
}

SendMode("Event")
SetKeyDelay(30, 30)

global running         := false
global g_SessionCycles := 0
global g_StartTime     := 0
global g_HoldTime      := 5.0
global g_PreDelay      := 0.0
global g_HitTime       := 4.0

global E_SCAN := "sc012"

global CLR_BG       := "101216"
global CLR_CARD     := "1A1D23"
global CLR_GOLD     := "E8B339"
global CLR_GREEN    := "5EE07C"
global CLR_RED      := "E06060"
global CLR_TEXT     := "E8E8EC"
global CLR_TEXT_DIM := "7A7A85"

global MyGui := ""
global StatusText := ""
global StatsCyclesText := ""
global StatsTimeText := ""
global StartBtn := ""
global EditHold := ""
global EditPre := ""
global EditHit := ""
global AdminBadge := ""
global StateFile := A_ScriptDir "\career.ini"

LoadSettingsSilent()
BuildGui()
OnExit((*) => OnAppExit())

E::   ToggleBot()
F10:: ToggleShowHide()
F2::  ExitBot()

ReleaseE() {
    try Send("{" E_SCAN " up}")
}

OnAppExit(*) {
    global running
    if (running)
        running := false
    ReleaseE()
    try {
        ReadGuiValues()
        SaveSettingsSilent()
    }
}

SafeFloat(val, def := 0.0) {
    if (val = "")
        return def
    val := StrReplace(val, ",", ".")
    try
        return Float(val)
    catch
        return def
}

SetStatus(msg, color := "") {
    global StatusText, CLR_TEXT_DIM
    if IsObject(StatusText) {
        StatusText.Value := msg
        if (color != "")
            StatusText.SetFont(Format("s9 Bold c{}", color), "Segoe UI")
        else
            StatusText.SetFont(Format("s9 c{}", CLR_TEXT_DIM), "Segoe UI")
    }
}

ReadGuiValues() {
    global g_HoldTime, g_PreDelay, g_HitTime, EditHold, EditPre, EditHit
    if IsObject(EditHold)
        g_HoldTime := Max(SafeFloat(EditHold.Value, 5), 0.1)
    if IsObject(EditPre)
        g_PreDelay := Max(SafeFloat(EditPre.Value, 0), 0)
    if IsObject(EditHit)
        g_HitTime := Max(SafeFloat(EditHit.Value, 4), 0)
}

UpdateStatsUI() {
    global StatsCyclesText, StatsTimeText, g_SessionCycles, g_StartTime, running
    if !IsObject(StatsCyclesText) || !IsObject(StatsTimeText)
        return
    StatsCyclesText.Value := g_SessionCycles
    if (running && g_StartTime > 0) {
        secs := Floor((A_TickCount - g_StartTime) / 1000)
        StatsTimeText.Value := Format("{:02d}:{:02d}", Floor(secs / 60), Mod(secs, 60))
    } else {
        StatsTimeText.Value := "00:00"
    }
}

BuildGui() {
    global MyGui, StatusText, StatsCyclesText, StatsTimeText, StartBtn, AdminBadge
    global EditHold, EditPre, EditHit
    global CLR_BG, CLR_CARD, CLR_GOLD, CLR_TEXT, CLR_TEXT_DIM, CLR_GREEN, CLR_RED
    global g_HoldTime, g_PreDelay, g_HitTime

    MyGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "⛏️ Карьер")
    MyGui.BackColor := CLR_BG
    MyGui.MarginX := 15
    MyGui.MarginY := 15
    MyGui.SetFont("s10", "Segoe UI")

    ; --- Программный баннер (GDI+) с fallback ---
    bannerBmp := DrawBannerBitmap(580, 72, "0d0b08", "1a1410", "E8B339")
    bannerOk := false
    if (bannerBmp) {
        try {
            MyGui.Add("Picture", "x0 y0 w580 h72", "HBITMAP:*" . bannerBmp)
            bannerOk := true
        }
    }
    if (!bannerOk)
        MyGui.Add("Text", Format("x0 y0 w580 h72 Background{}", CLR_BG), "")

    MyGui.Add("Text", Format("x-15 y-15 w620 h3 Background{}", CLR_GOLD), "")

    title := MyGui.Add("Text", "x15 y10 w250 h30 BackgroundTrans", "⛏️ Карьер")
    title.SetFont(Format("s16 Bold c{}", CLR_GOLD), "Segoe UI")

    sub := MyGui.Add("Text", "x20 y42 w300 h20 BackgroundTrans", "АВТОМАТИЗАЦИЯ ДОБЫЧИ")
    sub.SetFont(Format("s8 Bold c{}", CLR_TEXT_DIM), "Segoe UI")

    AdminBadge := MyGui.Add("Text", Format("x400 y15 w165 h22 +0x200 Center Background{}", CLR_CARD), "")
    AdminBadge.SetFont("s8 Bold", "Segoe UI")
    if A_IsAdmin {
        AdminBadge.Opt("c" CLR_GREEN)
        AdminBadge.Value := "🛡 АДМИН"
    } else {
        AdminBadge.Opt("c" CLR_RED)
        AdminBadge.Value := "⚠ БЕЗ АДМИНА"
    }

    MyGui.Add("Text", Format("x15 y85 w550 h140 Background{}", CLR_CARD), "")

    MyGui.Add("Text", Format("x30 y100 w220 Background{} c{}", CLR_CARD, CLR_TEXT), "Время зажатия клавиши (сек):")
    EditHold := MyGui.Add("Edit", Format("x260 y97 w80 h26 Center Background{} c{} -E0x200", CLR_BG, CLR_TEXT), Format("{:.2f}", g_HoldTime))

    MyGui.Add("Text", Format("x30 y135 w220 Background{} c{}", CLR_CARD, CLR_TEXT), "Пауза ПЕРЕД нажатием (сек):")
    EditPre := MyGui.Add("Edit", Format("x260 y132 w80 h26 Center Background{} c{} -E0x200", CLR_BG, CLR_TEXT), Format("{:.2f}", g_PreDelay))

    MyGui.Add("Text", Format("x30 y170 w220 Background{} c{}", CLR_CARD, CLR_TEXT), "Пауза ПОСЛЕ — удары (сек):")
    EditHit := MyGui.Add("Edit", Format("x260 y167 w80 h26 Center Background{} c{} -E0x200", CLR_BG, CLR_TEXT), Format("{:.2f}", g_HitTime))

    DarkMode(EditHold)
    DarkMode(EditPre)
    DarkMode(EditHit)

    MyGui.Add("Text", Format("x15 y235 w550 h85 Background{}", CLR_CARD), "")

    MyGui.Add("Text", Format("x30 y250 w160 Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Циклов за сессию:")
    StatsCyclesText := MyGui.Add("Text", Format("x200 y250 w150 Background{} c{}", CLR_CARD, CLR_GOLD), "0")
    StatsCyclesText.SetFont("s11 Bold")

    MyGui.Add("Text", Format("x30 y282 w160 Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Время в работе:")
    StatsTimeText := MyGui.Add("Text", Format("x200 y282 w150 Background{} c{}", CLR_CARD, CLR_GREEN), "00:00")
    StatsTimeText.SetFont("s11 Bold")

    yBtn := 335

    StartBtn := MyGui.Add("Text", Format("x15 y{} w170 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_GOLD), "▶ Запустить (E)")
    StartBtn.SetFont("s11 Bold", "Segoe UI")
    StartBtn.OnEvent("Click", ToggleBot)

    saveBtn := MyGui.Add("Text", Format("x195 y{} w115 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_TEXT), "💾 Сохранить")
    saveBtn.OnEvent("Click", SaveSettings)

    loadBtn := MyGui.Add("Text", Format("x320 y{} w115 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_TEXT), "📂 Загрузить")
    loadBtn.OnEvent("Click", LoadSettings)

    hideBtn := MyGui.Add("Text", Format("x445 y{} w120 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_GOLD), "👁 Скрыть (F10)")
    hideBtn.OnEvent("Click", ToggleShowHide)

    yStatus := yBtn + 55
    StatusText := MyGui.Add("Text", Format("x20 y{} w540", yStatus), "Готов. Нажмите E (или У) для старта.")
    StatusText.SetFont(Format("s9 c{}", CLR_TEXT_DIM), "Segoe UI")

    yHelp1 := yStatus + 25
    MyGui.Add("Text", Format("x20 y{} w540 c{}", yHelp1, CLR_TEXT_DIM),
        "E / У — старт/стоп (одна физическая клавиша)  ·  F10 — скрыть  ·  F2 — выход")
    MyGui.Add("Text", Format("x20 y{} w540 c{}", yHelp1 + 18, CLR_TEXT_DIM),
        "Бот зажимает ту же клавишу E/У в игре — скан-код, работает в любой раскладке.")
    MyGui.Add("Text", Format("x20 y{} w540 c{}", yHelp1 + 36, CLR_TEXT_DIM),
        "⚠ Пока бот работает, физическое E в игре не сработает (перехватывается хоткеем).")

    MyGui.Add("Text", Format("x-15 y{} w620 h3 Background{}", yHelp1 + 65, CLR_GOLD), "")

    authorTxt := MyGui.Add("Text", Format("x15 y{} w550 h16 Center Background{} c{}", yHelp1 + 73, CLR_BG, CLR_GOLD), "Автор: GRESHNIK32")
    authorTxt.SetFont("s9 Bold", "Segoe UI")

    MyGui.OnEvent("Close", (*) => ExitApp())

    MyGui.Show(Format("w580 h{}", yHelp1 + 100))

    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", MyGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", MyGui.Hwnd, "UInt", 20, "Int*", 1, "UInt", 4)

    UpdateStatsUI()
}

ToggleBot(*) {
    global running, StartBtn, CLR_CARD, CLR_GREEN, CLR_GOLD, CLR_RED
    global g_SessionCycles, g_StartTime

    if (running) {
        running := false
        SetTimer(UpdateStatsUI, 0)
        ReleaseE()
        StartBtn.Text := "▶ Запустить (E)"
        StartBtn.Opt(Format("Background{} c{}", CLR_CARD, CLR_GOLD))
        SetStatus("Остановлено. Циклов: " g_SessionCycles, CLR_GOLD)
        try SoundBeep(400, 80)
        return
    }

    ReadGuiValues()

    if !TryActivateGame() {
        SetStatus("⚠ Игра не найдена — откройте игру и повторите E", CLR_RED)
        try SoundBeep(300, 200)
        return
    }

    while GetKeyState(E_SCAN, "P")
        Sleep(20)

    Sleep(200)

    running         := true
    g_SessionCycles := 0
    g_StartTime     := A_TickCount

    StartBtn.Text := "■ Остановить (E)"
    StartBtn.Opt(Format("Background1A3A1A c{}", CLR_GREEN))
    SetStatus("Работает... (F10 — скрыть окно)", CLR_GREEN)
    UpdateStatsUI()
    try SoundBeep(800, 100)

    SetTimer(UpdateStatsUI, 500)
    SetTimer(BotLoop, -1)
}

SleepChunks(ms) {
    global running
    end := A_TickCount + ms
    while (running && A_TickCount < end) {
        remaining := end - A_TickCount
        Sleep(Min(remaining, 50))
    }
}

BotLoop() {
    global running, g_HoldTime, g_PreDelay, g_HitTime, E_SCAN
    global g_SessionCycles, CLR_GOLD

    while (running) {
        if (g_PreDelay > 0) {
            SleepChunks(Round(g_PreDelay * 1000))
            if (!running)
                break
        }
        if (!running)
            break

        Send("{" E_SCAN " down}")
        SleepChunks(Round(g_HoldTime * 1000))
        Send("{" E_SCAN " up}")

        if (!running)
            break

        if (g_HitTime > 0) {
            SleepChunks(Round(g_HitTime * 1000))
            if (!running)
                break
        }

        g_SessionCycles += 1
        SetStatus(Format("Работает... Циклов: {}", g_SessionCycles), CLR_GOLD)
        UpdateStatsUI()
    }
}

ToggleShowHide(*) {
    global MyGui
    if !IsObject(MyGui)
        return
    if DllCall("IsWindowVisible", "Ptr", MyGui.Hwnd)
        MyGui.Hide()
    else
        MyGui.Show()
}

ExitBot(*) {
    global running
    running := false
    ReleaseE()
    ExitApp()
}

SaveSettings(*) {
    global StateFile, CLR_GREEN, CLR_RED
    ReadGuiValues()
    if SaveSettingsSilent()
        SetStatus("Сохранено в " StateFile, CLR_GREEN)
    else
        SetStatus("Ошибка сохранения", CLR_RED)
}

SaveSettingsSilent() {
    global g_HoldTime, g_PreDelay, g_HitTime, StateFile
    content := ""
    content .= Format("HoldTime={:.3f}`n", g_HoldTime)
    content .= Format("PreDelay={:.3f}`n", g_PreDelay)
    content .= Format("HitTime={:.3f}`n", g_HitTime)
    try {
        f := FileOpen(StateFile, "w", "UTF-8")
        f.Write(content)
        f.Close()
        return true
    } catch {
        return false
    }
}

LoadSettings(*) {
    global EditHold, EditPre, EditHit, g_HoldTime, g_PreDelay, g_HitTime
    global StateFile, CLR_GREEN, CLR_RED
    if !LoadSettingsSilent() {
        SetStatus("Файл не найден: " StateFile, CLR_RED)
        return
    }
    EditHold.Value := Format("{:.2f}", g_HoldTime)
    EditPre.Value  := Format("{:.2f}", g_PreDelay)
    EditHit.Value  := Format("{:.2f}", g_HitTime)
    SetStatus("Загружено из " StateFile, CLR_GREEN)
}

LoadSettingsSilent() {
    global g_HoldTime, g_PreDelay, g_HitTime, StateFile
    try {
        if !FileExist(StateFile)
            return false
        for line in StrSplit(FileRead(StateFile, "UTF-8"), "`n", "`r") {
            if RegExMatch(line, "^HoldTime=([\d.]+)", &m)
                g_HoldTime := Float(m[1])
            if RegExMatch(line, "^PreDelay=([\d.]+)", &m)
                g_PreDelay := Float(m[1])
            if RegExMatch(line, "^HitTime=([\d.]+)", &m)
                g_HitTime := Float(m[1])
        }
        return true
    } catch {
        return false
    }
}

; ============================================================
;  Программный баннер (GDI+)
; ============================================================
DrawBannerBitmap(w, h, colorFrom, colorTo, accentColor) {
    static ready := false, pToken := 0
    if !ready {
        si := Buffer(24, 0)
        NumPut("UInt", 1, si, 0)                 ; GdiplusVersion = 1
        if (DllCall("gdiplus\GdiplusStartup", "UPtr*", &pToken, "Ptr", si, "Ptr", 0) != 0)
            return 0
        ready := true
    }

    pBitmap := 0
    ; PixelFormat32bppRGB = 0x22009 (без альфы — надёжнее для HBITMAP)
    if (DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", w, "Int", h, "Int", 0, "Int", 0x22009, "Ptr", 0, "Ptr*", &pBitmap) != 0 || !pBitmap)
        return 0

    pGfx := 0
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pBitmap, "Ptr*", &pGfx)
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", pGfx, "Int", 4)

    ; --- Диагональный градиент (I-версия, integer-координаты) ---
    pt1 := Buffer(8, 0), pt2 := Buffer(8, 0)
    NumPut("Int", 0, pt1, 0), NumPut("Int", 0, pt1, 4)
    NumPut("Int", w, pt2, 0), NumPut("Int", h, pt2, 4)
    cFrom := 0xFF000000 | Integer("0x" colorFrom)
    cTo   := 0xFF000000 | Integer("0x" colorTo)
    pBrush := 0
    if (DllCall("gdiplus\GdipCreateLineBrushI", "Ptr", pt1, "Ptr", pt2, "UInt", cFrom, "UInt", cTo, "Int", 0, "Ptr*", &pBrush) = 0 && pBrush) {
        DllCall("gdiplus\GdipFillRectangleI", "Ptr", pGfx, "Ptr", pBrush, "Int", 0, "Int", 0, "Int", w, "Int", h)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", pBrush)
    }

    ; --- Сетка 24px ---
    pGrid := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", 0x10FFFFFF, "Float", 1.0, "Int", 2, "Ptr*", &pGrid)
    if pGrid {
        x := 24
        while (x < w) {
            DllCall("gdiplus\GdipDrawLineI", "Ptr", pGfx, "Ptr", pGrid, "Int", x, "Int", 0, "Int", x, "Int", h)
            x += 24
        }
        y := 24
        while (y < h) {
            DllCall("gdiplus\GdipDrawLineI", "Ptr", pGfx, "Ptr", pGrid, "Int", 0, "Int", y, "Int", w, "Int", y)
            y += 24
        }
        DllCall("gdiplus\GdipDeletePen", "Ptr", pGrid)
    }

    ; --- Диагональные штрихи справа-сверху ---
    pDiag := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", 0x18FFFFFF, "Float", 1.0, "Int", 2, "Ptr*", &pDiag)
    if pDiag {
        i := 0
        while (i < 5) {
            off := 30 + i * 25
            DllCall("gdiplus\GdipDrawLineI", "Ptr", pGfx, "Ptr", pDiag, "Int", w - off, "Int", 0, "Int", w, "Int", off)
            i++
        }
        DllCall("gdiplus\GdipDeletePen", "Ptr", pDiag)
    }

    ; --- Акцентная линия снизу ---
    cAcc := 0xFF000000 | Integer("0x" accentColor)
    pAcc := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", cAcc, "Float", 2.0, "Int", 2, "Ptr*", &pAcc)
    if pAcc {
        DllCall("gdiplus\GdipDrawLineI", "Ptr", pGfx, "Ptr", pAcc, "Int", 0, "Int", h - 2, "Int", w, "Int", h - 2)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pAcc)
    }

    ; --- Акцентный уголок справа-сверху ---
    pCorner := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", cAcc, "Float", 2.0, "Int", 2, "Ptr*", &pCorner)
    if pCorner {
        DllCall("gdiplus\GdipDrawLineI", "Ptr", pGfx, "Ptr", pCorner, "Int", w - 90, "Int", 1, "Int", w - 1, "Int", 1)
        DllCall("gdiplus\GdipDrawLineI", "Ptr", pGfx, "Ptr", pCorner, "Int", w - 2, "Int", 1, "Int", w - 2, "Int", 55)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pCorner)
    }

    hBmp := 0
    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", pBitmap, "Ptr*", &hBmp, "UInt", 0xFF000000)

    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pGfx)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", pBitmap)
    return hBmp
}
