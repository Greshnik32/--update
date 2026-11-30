#Requires AutoHotkey v2.0
#SingleInstance Force
; @name: 🛢️ Нефтескважина
; @window: 🛢️ Нефтескважина
; @desc: 4 точки · F4 след. · F5–F8 точки · F9 старт · F10 скрыть

SendMode("Event")
CoordMode("Mouse", "Screen")

; ============================================================
;  НАСТРОЙКИ АВТООБНОВЛЕНИЯ
; ============================================================
global SCRIPT_VERSION   := "1.0"
global UPDATE_CHECK_URL := "https://raw.githubusercontent.com/Greshnik32/--update/refs/heads/main/version.txt"

; --- Основные переменные ---
global running          := false
global currentIndex     := 1
global clickCount       := 0
global nextCaptureIndex := 1
global g_BarrelCount    := 0
global g_TotalBarrels   := 0

global HKConfigGui         := ""
global HKConfigTexts       := Map()
global g_HotkeyCaptureMods := ""

; --- Палитра ---
global CLR_BG       := "101216"
global CLR_CARD     := "1A1D23"
global CLR_GOLD     := "E8B339"
global CLR_GREEN    := "5EE07C"
global CLR_RED      := "E06060"
global CLR_TEXT     := "E8E8EC"
global CLR_TEXT_DIM := "7A7A85"

global FuelPrices := Map(
    "Бензин",  {min: 50, avg: 126, max: 200},
    "Солярка", {min: 50, avg: 123, max: 200},
    "Керосин", {min: 50, avg: 121, max: 200}
)

global Points := [
    {x: 0, y: 0, hold: 100, delay: 500, captured: false},
    {x: 0, y: 0, hold: 100, delay: 500, captured: false},
    {x: 0, y: 0, hold: 100, delay: 500, captured: false},
    {x: 0, y: 0, hold: 100, delay: 500, captured: false}
]
global XEdits := [], YEdits := [], HoldEdits := [], DelayEdits := []

global DefaultHotkeys := Map(
    "capture_next", "F4", "capture1", "F5", "capture2", "F6",
    "capture3", "F7", "capture4", "F8", "toggle", "F9",
    "showhide", "F10", "exit", "F12"
)
global ActionLabels := Map(
    "capture_next", "Следующая точка", "capture1", "Захват точки 1",
    "capture2", "Захват точки 2", "capture3", "Захват точки 3",
    "capture4", "Захват точки 4", "toggle", "Старт / Стоп",
    "showhide", "Показать / Скрыть", "exit", "Выход"
)
global Hotkeys        := Map()
global HotkeyHandlers := Map()

LoadSettingsSilent()
InitHotkeys()
BuildGui()

SetTimer(() => CheckForUpdates(true), -3000)
OnExit((*) => OnAppExit())
return

; ============================================================
;  МОДУЛЬ АВТООБНОВЛЕНИЯ (С ПРОГРЕСС-БАРОМ)
; ============================================================

DownloadWithProgress(url, dest, pBar, pText) {
    try FileDelete(dest)
    totalSize := 0
    
    try {
        reqHead := ComObject("WinHttp.WinHttpRequest.5.1")
        reqHead.Open("GET", url, false)
        reqHead.SetRequestHeader("Range", "bytes=0-0")
        reqHead.Send()
        if (reqHead.Status = 206 || reqHead.Status = 200) {
            cr := reqHead.GetResponseHeader("Content-Range")
            if (cr != "") {
                RegExMatch(cr, "/(\d+)$", &m)
                totalSize := Integer(m[1])
            } else {
                cl := reqHead.GetResponseHeader("Content-Length")
                if (cl != "")
                    totalSize := Integer(cl)
            }
        }
    }
    
    if (totalSize <= 0) {
        try {
            Download(url, dest)
            if IsObject(pBar) && IsObject(pText) {
                pBar.Value := 100
                pText.Value := "Скачивание: 100%"
            }
            return true
        } catch {
            return false
        }
    }
    
    chunkSize := 1024 * 1024
    startByte := 0
    f := FileOpen(dest, "w")
    
    while (startByte < totalSize) {
        endByte := Min(startByte + chunkSize - 1, totalSize - 1)
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.Open("GET", url, false)
        req.SetRequestHeader("Range", "bytes=" startByte "-" endByte)
        req.Send()
        
        if (req.Status = 206 || req.Status = 200) {
            body := req.ResponseBody
            stream := ComObject("ADODB.Stream")
            stream.Type := 1
            stream.Open()
            stream.Write(body)
            stream.SaveToFile(A_Temp "\temp_chunk.bin", 2)
            stream.Close()
            
            chunkData := FileRead(A_Temp "\temp_chunk.bin", "RAW")
            f.RawWrite(chunkData)
            try FileDelete(A_Temp "\temp_chunk.bin")
        } else {
            f.Close()
            return false
        }
        
        startByte := endByte + 1
        percent := Round((startByte / totalSize) * 100)
        
        if IsObject(pBar) && IsObject(pText) {
            pBar.Value := percent
            pText.Value := Format("Скачивание: {}%", percent)
            Sleep(10)
        }
    }
    f.Close()
    return true
}

CheckForUpdates(silent := false) {
    global SCRIPT_VERSION, UPDATE_CHECK_URL
    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.Open("GET", UPDATE_CHECK_URL, false)
        whr.Send()
        if (whr.Status != 200)
            throw Error("Сервер вернул код " whr.Status)
        
        response := whr.ResponseText
        remoteVer := "", dlUrl := "", changelog := ""
        
        for line in StrSplit(response, "`n", "`r") {
            if RegExMatch(line, "i)^Version=(.+)$", &m)
                remoteVer := Trim(m[1])
            else if RegExMatch(line, "i)^Url=(.+)$", &m)
                dlUrl := Trim(m[1])
            else if RegExMatch(line, "i)^Changelog=(.+)$", &m)
                changelog := Trim(m[1])
        }
        
        if (remoteVer = "" || dlUrl = "") {
            if (!silent)
                MsgBox("Не удалось прочитать файл обновления (неверный формат).", "Ошибка", "Iconx")
            return
        }
        
        if (remoteVer != SCRIPT_VERSION) {
            ShowUpdateGui(remoteVer, changelog, dlUrl)
        } else {
            if (!silent)
                MsgBox("У вас установлена последняя версия (" SCRIPT_VERSION ")!", "Обновлений нет", "Iconi")
        }
    } catch as e {
        if (!silent)
            MsgBox("Ошибка проверки обновлений.`nПроверьте интернет-соединение.`n`n" e.Message, "Ошибка", "Iconx")
    }
}

ShowUpdateGui(newVer, changelog, dlUrl) {
    global SCRIPT_VERSION, CLR_BG, CLR_CARD, CLR_GOLD, CLR_TEXT, CLR_TEXT_DIM, CLR_GREEN
    
    uGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "Доступно обновление!")
    uGui.BackColor := CLR_BG
    uGui.MarginX := 15
    uGui.MarginY := 15
    uGui.SetFont("s10", "Segoe UI")
    
    uGui.Add("Text", Format("x-15 y-15 w430 h3 Background{}", CLR_GOLD), "")
    
    t1 := uGui.Add("Text", Format("x15 y15 w400 h35 Background{} c{}", CLR_BG, CLR_GOLD), "🚀 Доступна новая версия!")
    t1.SetFont("s14 Bold")
    
    uGui.Add("Text", Format("x15 y60 w200 Background{} c{}", CLR_BG, CLR_TEXT), "Текущая версия: " SCRIPT_VERSION)
    t3 := uGui.Add("Text", Format("x15 y80 w200 Background{} c{}", CLR_BG, CLR_GREEN), "Новая версия: " newVer)
    t3.SetFont("Bold")
    
    uGui.Add("Text", Format("x15 y110 w400 h120 Background{}", CLR_CARD), "")
    uGui.Add("Text", Format("x25 y120 w380 Background{} c{}", CLR_CARD, CLR_GOLD), "Что нового:")
    
    clText := StrReplace(changelog, "; ", "`n• ")
    if (clText != "")
        clText := "• " clText
        
    uGui.Add("Edit", Format("x25 y145 w380 h75 Background{} c{} ReadOnly -E0x200 Multi", CLR_BG, CLR_TEXT), clText)
    
    pBar := uGui.Add("Progress", Format("x15 y250 w400 h22 Background{} c{}", CLR_BG, CLR_GOLD), 0)
    pText := uGui.Add("Text", Format("x15 y275 w400 Center Background{} c{}", CLR_BG, CLR_TEXT), "")
    pBar.Visible := false
    pText.Visible := false
    
    btnUpdate := uGui.Add("Text", Format("x15 y250 w190 h36 +0x200 +0x100 Center Background{} c{}", CLR_GOLD, CLR_BG), "✅ Обновить сейчас")
    btnUpdate.SetFont("s10 Bold")
    
    btnLater := uGui.Add("Text", Format("x225 y250 w190 h36 +0x200 +0x100 Center Background{} c{}", CLR_CARD, CLR_TEXT), "⏳ Напомнить позже")
    btnLater.OnEvent("Click", (*) => uGui.Destroy())
    
    btnUpdate.OnEvent("Click", (*) => StartUpdate(dlUrl, A_ScriptFullPath, uGui, pBar, pText, btnUpdate, btnLater))
    
    uGui.OnEvent("Close", (*) => uGui.Destroy())
    uGui.Show("w430 h305 Center")
    
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", uGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", uGui.Hwnd, "UInt", 20, "Int*", 1, "UInt", 4)
}

StartUpdate(dlUrl, targetPath, uGui, pBar, pText, btnUpdate, btnLater) {
    btnUpdate.Visible := false
    btnLater.Visible := false
    pBar.Visible := true
    pText.Visible := true
    pText.Value := "Подключение..."
    
    SplitPath(targetPath, , , &ext, &name_no_ext)
    tempFile := A_Temp "\" name_no_ext "_update." ext
    
    if DownloadWithProgress(dlUrl, tempFile, pBar, pText) {
        pText.Value := "Завершение обновления..."
        batFile := A_Temp "\updater_script.bat"
        pid := DllCall("GetCurrentProcessId")
        
        ; АБСОЛЮТНО ЧИСТАЯ СБОРКА BAT-ФАЙЛА
        batContent := "@echo off`r`n"
        batContent .= ":wait`r`n"
        batContent .= Format('tasklist /FI "PID eq {1}" 2>NUL | find /I "{1}" >NUL', pid) "`r`n"
        batContent .= "if not errorlevel 1 (`r`n"
        batContent .= "    timeout /t 1 /nobreak >nul`r`n"
        batContent .= "    goto wait`r`n"
        batContent .= ")`r`n"
        batContent .= Format('del "{1}"', targetPath) "`r`n"
        batContent .= Format('move "{1}" "{2}"', tempFile, targetPath) "`r`n"
        
        if A_IsCompiled
            batContent .= Format('start "" "{1}"', targetPath) "`r`n"
        else
            batContent .= Format('start "" "{1}" "{2}"', A_AhkPath, targetPath) "`r`n"
            
        batContent .= "del `"%~f0`"`r`n"
        
        try FileDelete(batFile)
        FileAppend(batContent, batFile, "CP866")
        Run('"' batFile '"', , "Hide")
        ExitApp()
    } else {
        MsgBox("Ошибка скачивания. Проверьте соединение.", "Ошибка", "Iconx")
        btnUpdate.Visible := true
        btnLater.Visible := true
        pBar.Visible := false
        pText.Visible := false
    }
}

; ============================================================
;  Завершение — авто-сохранение
; ============================================================

OnAppExit(*) {
    global running
    if (running) {
        running := false
        SetTimer(DoClick, 0)
    }
    try {
        ReadGuiValues()
        SaveSettingsSilent()
    }
}

; ============================================================
;  Утилиты
; ============================================================

SafeInt(val, def := 0) {
    if (val = "")
        return def
    try
        return Integer(val)
    catch
        return def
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

FmtSec(ms) {
    s := Format("{:.3f}", ms / 1000)
    s := RegExReplace(s, "0+$", "")
    if (SubStr(s, -1) = ".")
        s := SubStr(s, 1, -1)
    if (s = "" || s = "-")
        s := "0"
    return s
}

SetStatus(msg, color := "") {
    global StatusText, CLR_TEXT_DIM, CLR_GREEN, CLR_RED, CLR_GOLD
    if IsObject(StatusText) {
        StatusText.Value := msg
        if (color != "")
            StatusText.SetFont(Format("s9 Bold c{}", color), "Segoe UI")
        else
            StatusText.SetFont(Format("s9 c{}", CLR_TEXT_DIM), "Segoe UI")
    }
}

UpdatePoint(index, x, y) {
    global XEdits, YEdits, Points
    XEdits[index].Value := x
    YEdits[index].Value := y
    Points[index].x := x
    Points[index].y := y
    Points[index].captured := true
}

ReadGuiValues() {
    global Points, XEdits, YEdits, HoldEdits, DelayEdits
    Loop 4 {
        i := A_Index
        Points[i].x := SafeInt(XEdits[i].Value, 0)
        Points[i].y := SafeInt(YEdits[i].Value, 0)
        holdSec  := SafeFloat(HoldEdits[i].Value,  0.1)
        delaySec := SafeFloat(DelayEdits[i].Value, 0.5)
        Points[i].hold  := Max(Round(holdSec  * 1000), 10)
        Points[i].delay := Max(Round(delaySec * 1000), 1)
    }
}

DarkMode(cmd) {
    try DllCall("uxtheme\SetWindowTheme", "Ptr", cmd.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)
}

UpdateStatsUI() {
    global g_BarrelCount, g_TotalBarrels, StatsText, TotalStatsText, ProfitText, LevelDDL, FuelDDL, BonusCB, FuelPrices
    if !IsObject(StatsText)
        return

    StatsText.Value := Format("{} шт.", g_BarrelCount)
    TotalStatsText.Value := Format("{} шт.", g_TotalBarrels)

    fuel := FuelDDL.Text
    if (fuel = "")
        fuel := "Бензин"
    
    p := FuelPrices[fuel]
    mult := BonusCB.Value ? 1.2 : 1.0
    
    pMin := Round(p.min * mult)
    pAvg := Round(p.avg * mult)
    pMax := Round(p.max * mult)
    
    totMin := g_BarrelCount * pMin
    totAvg := g_BarrelCount * pAvg
    totMax := g_BarrelCount * pMax
    
    ProfitText.Value := Format("${} - ${} (ср. ${})", totMin, totMax, totAvg)
}

ResetBarrels(*) {
    global g_BarrelCount, CLR_RED
    g_BarrelCount := 0
    UpdateStatsUI()
    SetStatus("Счетчик сессии сброшен", CLR_RED)
}

ResetTotalBarrels(*) {
    global g_TotalBarrels, CLR_RED
    if (MsgBox("Вы уверены, что хотите сбросить счетчик ВСЕГО собранного топлива за всё время?", "Подтверждение", "YesNo Icon!") = "Yes") {
        g_TotalBarrels := 0
        UpdateStatsUI()
        SaveSettingsSilent()
        SetStatus("Общий счетчик сброшен", CLR_RED)
    }
}

; ============================================================
;  Горячие клавиши
; ============================================================

InitHotkeys() {
    global Hotkeys, DefaultHotkeys, HotkeyHandlers

    HotkeyHandlers := Map(
        "capture_next", CaptureNextPoint, "capture1", CaptureHotkey.Bind(1),
        "capture2", CaptureHotkey.Bind(2), "capture3", CaptureHotkey.Bind(3),
        "capture4", CaptureHotkey.Bind(4), "toggle", ToggleRun,
        "showhide", ToggleShowHide, "exit", ExitAppHandler
    )

    for k, v in DefaultHotkeys
        Hotkeys[k] := v
    LoadHotkeysFromFile()

    for action, hk in Hotkeys {
        try {
            Hotkey(hk, HotkeyHandlers[action], "On")
        } catch {
            Hotkeys[action] := DefaultHotkeys[action]
            try Hotkey(DefaultHotkeys[action], HotkeyHandlers[action], "On")
        }
    }
}

ChangeHotkey(action, newHk) {
    global Hotkeys, HotkeyHandlers, ActionLabels, CLR_RED

    if (newHk = "" || RegExReplace(newHk, "[\^!+#]", "") = "") {
        SetStatus("Клавиша должна содержать не только модификатор", CLR_RED)
        return false
    }

    for other, hk in Hotkeys {
        if (other != action && hk = newHk) {
            SetStatus(Format("Клавиша {} уже занята: {}", newHk, ActionLabels[other]), CLR_RED)
            return false
        }
    }

    oldHk   := Hotkeys[action]
    handler := HotkeyHandlers[action]

    try Hotkey(oldHk, handler, "Off")

    try {
        Hotkey(newHk, handler, "On")
    } catch as e {
        try Hotkey(oldHk, handler, "On")
        SetStatus(Format("Не удалось: {}", e.Message), CLR_RED)
        return false
    }

    Hotkeys[action] := newHk
    SaveHotkeysToFile()
    return true
}

SaveHotkeysToFile() {
    global Hotkeys
    content := ""
    for action, hk in Hotkeys
        content .= Format("Hotkey_{}={}`n", action, hk)
    try {
        f := FileOpen(A_ScriptDir "\hotkeys.ini", "w", "UTF-8")
        f.Write(content)
        f.Close()
    }
}

LoadHotkeysFromFile() {
    global Hotkeys
    file := A_ScriptDir "\hotkeys.ini"
    if !FileExist(file)
        return
    try {
        for line in StrSplit(FileRead(file, "UTF-8"), "`n", "`r") {
            if RegExMatch(line, "^Hotkey_(\w+)=(.+?)\s*$", &m) {
                if Hotkeys.Has(m[1])
                    Hotkeys[m[1]] := m[2]
            }
        }
    }
}

ResetAllHotkeys() {
    global Hotkeys, HotkeyHandlers, DefaultHotkeys
    for action, hk in Hotkeys {
        try Hotkey(hk, HotkeyHandlers[action], "Off")
    }
    for action, defHk in DefaultHotkeys {
        Hotkeys[action] := defHk
        try Hotkey(defHk, HotkeyHandlers[action], "On")
    }
    SaveHotkeysToFile()
}

CaptureHotkey(index, *) {
    MouseGetPos(&mx, &my)
    UpdatePoint(index, mx, my)
    SetStatus(Format("Точка {} = {}, {}", index, mx, my), CLR_GOLD)
}

CaptureNextPoint(*) {
    global nextCaptureIndex
    if (nextCaptureIndex < 1 || nextCaptureIndex > 4)
        nextCaptureIndex := 1
    MouseGetPos(&mx, &my)
    idx := nextCaptureIndex
    UpdatePoint(idx, mx, my)
    nextCaptureIndex += 1
    if (nextCaptureIndex > 4) {
        SetStatus(Format("Точка {} = {}, {} — все 4 захвачены (след. снова 1)", idx, mx, my), CLR_GOLD)
        nextCaptureIndex := 1
    } else {
        SetStatus(Format("Точка {} = {}, {} — следующая: точка {}", idx, mx, my, nextCaptureIndex), CLR_GOLD)
    }
}

ToggleShowHide(*) {
    global MyGui
    if DllCall("IsWindowVisible", "Ptr", MyGui.Hwnd)
        MyGui.Hide()
    else
        MyGui.Show()
}

ExitAppHandler(*) {
    ExitApp()
}

; ============================================================
;  Главное окно
; ============================================================

BuildGui() {
    global XEdits, YEdits, HoldEdits, DelayEdits, StatusText, MyGui, StartBtn, Points, Hotkeys
    global CLR_BG, CLR_CARD, CLR_GOLD, CLR_TEXT, CLR_TEXT_DIM, CLR_GREEN, CLR_RED
    global LevelDDL, FuelDDL, BonusCB, StatsText, TotalStatsText, ProfitText

    MyGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "🛢️ Нефтескважина")
    MyGui.BackColor := CLR_BG
    MyGui.MarginX := 15
    MyGui.MarginY := 15
    MyGui.SetFont("s10", "Segoe UI")

    MyGui.Add("Text", Format("x-15 y-15 w620 h3 Background{}", CLR_GOLD), "")

    title := MyGui.Add("Text", Format("x15 y10 w250 h30 Background{}", CLR_BG), "🛢️ Нефтескважина")
    title.SetFont(Format("s16 Bold c{}", CLR_GOLD), "Segoe UI")
    
    updateBtn := MyGui.Add("Text", Format("x320 y15 w100 h24 +0x200 +0x100 Center Background{} c{}", CLR_CARD, CLR_GOLD), "🔄 Обновления")
    updateBtn.OnEvent("Click", (*) => CheckForUpdates(false))
    
    sub := MyGui.Add("Text", Format("x20 y42 w300 h20 Background{}", CLR_BG), "АВТОМАТИЗАЦИЯ ДЕЙСТВИЙ")
    sub.SetFont(Format("s8 Bold c{}", CLR_TEXT_DIM), "Segoe UI")

    ; --- Таблица точек ---
    MyGui.Add("Text", Format("x15 y75 w550 h180 Background{}", CLR_CARD), "")

    MyGui.Add("Text", Format("x25  y85 w40  Center Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "№")
    MyGui.Add("Text", Format("x70  y85 w70  Center Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "X")
    MyGui.Add("Text", Format("x150 y85 w70  Center Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Y")
    MyGui.Add("Text", Format("x230 y85 w90  Center Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Держать")
    MyGui.Add("Text", Format("x330 y85 w90  Center Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Пауза")
    MyGui.Add("Text", Format("x440 y85 w110 Center Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Действие")

    Loop 4 {
        i := A_Index
        yPos := 110 + (i - 1) * 32

        numTxt := MyGui.Add("Text", Format("x25 y{} w40 Center Background{} c{}", yPos+3, CLR_CARD, CLR_GOLD), i)
        numTxt.SetFont("s10 Bold")

        xe := MyGui.Add("Edit", Format("x70 y{} w70 Background{} c{} -E0x200", yPos, CLR_BG, CLR_TEXT))
        ye := MyGui.Add("Edit", Format("x150 y{} w70 Background{} c{} -E0x200", yPos, CLR_BG, CLR_TEXT))
        he := MyGui.Add("Edit", Format("x230 y{} w90 Background{} c{} -E0x200 Center", yPos, CLR_BG, CLR_TEXT))
        de := MyGui.Add("Edit", Format("x330 y{} w90 Background{} c{} -E0x200 Center", yPos, CLR_BG, CLR_TEXT))
        
        XEdits.Push(xe)
        YEdits.Push(ye)
        HoldEdits.Push(he)
        DelayEdits.Push(de)
        
        DarkMode(xe)
        DarkMode(ye)
        DarkMode(he)
        DarkMode(de)

        capBtn := MyGui.Add("Text", Format("x440 y{} w110 h26 +0x200 +0x100 Center Background{} c{}", yPos-2, CLR_BG, CLR_GOLD), "Захватить")
        capBtn.OnEvent("Click", CaptureWithCountdown.Bind(i))
    }

    ; --- Настройки добычи ---
    MyGui.Add("Text", Format("x15 y265 w550 h65 Background{}", CLR_CARD), "")
    
    MyGui.Add("Text", Format("x30 y275 w60 Background{} c{}", CLR_CARD, CLR_TEXT), "Уровень:")
    LevelDDL := MyGui.Add("DropDownList", Format("x95 y273 w60 Background{} c{}", CLR_BG, CLR_TEXT), ["1", "2", "3"])
    LevelDDL.Choose(1)
    DarkMode(LevelDDL)
    
    MyGui.Add("Text", Format("x175 y275 w70 Background{} c{}", CLR_CARD, CLR_TEXT), "Топливо:")
    FuelDDL := MyGui.Add("DropDownList", Format("x245 y273 w110 Background{} c{}", CLR_BG, CLR_TEXT), ["Бензин", "Солярка", "Керосин"])
    FuelDDL.Choose(1)
    DarkMode(FuelDDL)

    BonusCB := MyGui.Add("Checkbox", Format("x380 y275 w160 Background{} c{}", CLR_CARD, CLR_GOLD), "Бонус +20% (3 часа)")
    
    LevelDDL.OnEvent("Change", (*) => UpdateStatsUI())
    FuelDDL.OnEvent("Change", (*) => UpdateStatsUI())
    BonusCB.OnEvent("Click", (*) => UpdateStatsUI())

    ; --- Статистика ---
    MyGui.Add("Text", Format("x15 y340 w550 h110 Background{}", CLR_CARD), "")
    
    MyGui.Add("Text", Format("x30 y355 w140 Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Собрано за сессию:")
    StatsText := MyGui.Add("Text", Format("x170 y355 w150 Background{} c{}", CLR_CARD, CLR_GOLD), "0 шт.")
    StatsText.SetFont("s11 Bold")
    
    resetStatsBtn := MyGui.Add("Text", Format("x330 y352 w110 h26 +0x200 +0x100 Center Background{} c{}", CLR_BG, CLR_RED), "❌ Сброс")
    resetStatsBtn.OnEvent("Click", ResetBarrels)

    MyGui.Add("Text", Format("x30 y385 w140 Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Всего за всё время:")
    TotalStatsText := MyGui.Add("Text", Format("x170 y385 w150 Background{} c{}", CLR_CARD, CLR_GREEN), "0 шт.")
    TotalStatsText.SetFont("s11 Bold")

    resetTotalBtn := MyGui.Add("Text", Format("x330 y382 w110 h26 +0x200 +0x100 Center Background{} c{}", CLR_BG, CLR_RED), "❌ Сброс")
    resetTotalBtn.OnEvent("Click", ResetTotalBarrels)

    MyGui.Add("Text", Format("x30 y415 w140 Background{} c{}", CLR_CARD, CLR_TEXT_DIM), "Примерная прибыль:")
    ProfitText := MyGui.Add("Text", Format("x170 y415 w350 Background{} c{}", CLR_CARD, CLR_GREEN), "$0 - $0 (ср. $0)")
    ProfitText.SetFont("s11 Bold")

    ; --- Кнопки управления ---
    yBtn := 475

    StartBtn := MyGui.Add("Text", Format("x15 y{} w170 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_GOLD), Format("▶ Старт ({})", Hotkeys["toggle"]))
    StartBtn.SetFont("s11 Bold", "Segoe UI")
    StartBtn.OnEvent("Click", ToggleRun)

    saveBtn := MyGui.Add("Text", Format("x195 y{} w115 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_TEXT), "💾 Сохранить")
    saveBtn.OnEvent("Click", SaveSettings)

    loadBtn := MyGui.Add("Text", Format("x320 y{} w115 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_TEXT), "📂 Загрузить")
    loadBtn.OnEvent("Click", LoadSettings)

    hkBtn := MyGui.Add("Text", Format("x445 y{} w120 h38 +0x200 +0x100 Center Background{} c{}", yBtn, CLR_CARD, CLR_GOLD), "⌨ Клавиши")
    hkBtn.OnEvent("Click", ShowHotkeyConfig)

    ; --- Статус и подсказки ---
    yStatus := yBtn + 55
    StatusText := MyGui.Add("Text", Format("x20 y{} w540", yStatus), "Готов. Захватите точки и нажмите Старт.")
    StatusText.SetFont(Format("s9 c{}", CLR_TEXT_DIM), "Segoe UI")

    yHelp1 := yStatus + 25
    MyGui.Add("Text", Format("x20 y{} w540 c{}", yHelp1, CLR_TEXT_DIM),
        Format("Точки: {} — след., {}–{} — 1–4 по отдельности.", Hotkeys["capture_next"], Hotkeys["capture1"], Hotkeys["capture4"]))
    MyGui.Add("Text", Format("x20 y{} w540 c{}", yHelp1 + 18, CLR_TEXT_DIM),
        Format("Старт/Стоп: {}  ·  Скрыть: {}  ·  Выход: {}", Hotkeys["toggle"], Hotkeys["showhide"], Hotkeys["exit"]))
    MyGui.Add("Text", Format("x20 y{} w540 c{}", yHelp1 + 36, CLR_TEXT_DIM),
        "Время — в секундах (1, 0.5, 1.25). Настройка клавиш — в меню '⌨ Клавиши'.")

    MyGui.Add("Text", Format("x-15 y{} w620 h3 Background{}", yHelp1 + 65, CLR_GOLD), "")

    MyGui.OnEvent("Close", (*) => ExitApp())
    
    MyGui.Show(Format("w580 h{}", yHelp1 + 80))

    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", MyGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", MyGui.Hwnd, "UInt", 20, "Int*", 1, "UInt", 4)
    
    UpdateStatsUI()
}

; ============================================================
;  Окно настройки горячих клавиш
; ============================================================

ShowHotkeyConfig(*) {
    global HKConfigGui, Hotkeys, ActionLabels, HKConfigTexts
    global CLR_BG, CLR_CARD, CLR_GOLD, CLR_TEXT, CLR_TEXT_DIM

    if IsObject(HKConfigGui) {
        try CloseHotkeyConfig()
    }
    HKConfigTexts := Map()

    HKConfigGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "Настройка горячих клавиш")
    HKConfigGui.BackColor := CLR_BG
    HKConfigGui.SetFont("s10", "Segoe UI")
    HKConfigGui.MarginX := 15
    HKConfigGui.MarginY := 15

    HKConfigGui.Add("Text", Format("x15  y15 w150 Background{} c{}", CLR_BG, CLR_GOLD), "Действие")
    HKConfigGui.Add("Text", Format("x180 y15 w120 Background{} c{}", CLR_BG, CLR_GOLD), "Клавиша")
    HKConfigGui.Add("Text", Format("x310 y15 w130 Background{} c{}", CLR_BG, CLR_GOLD), "Изменить")

    y := 45
    for action, label in ActionLabels {
        HKConfigGui.Add("Text", Format("x15 y{} w150 Background{} c{}", y, CLR_BG, CLR_TEXT), label)
        txt := HKConfigGui.Add("Text", Format("x180 y{} w120 Background{} c{}", y, CLR_BG, CLR_GOLD), Hotkeys[action])
        txt.SetFont("Bold")
        HKConfigTexts[action] := txt
        
        btn := HKConfigGui.Add("Button", Format("x310 y{} w130 h24", y - 3), "Изменить")
        btn.OnEvent("Click", StartHotkeyCapture.Bind(action))
        DarkMode(btn)
        y += 32
    }

    y += 10
    resetBtn := HKConfigGui.Add("Button", Format("x15 y{} w130 h32", y), "Сбросить всё")
    resetBtn.OnEvent("Click", (*) => (ResetAllHotkeys(), RefreshHotkeyConfig()))
    DarkMode(resetBtn)

    closeBtn := HKConfigGui.Add("Button", Format("x155 y{} w110 h32", y), "Закрыть")
    closeBtn.OnEvent("Click", (*) => CloseHotkeyConfig())
    DarkMode(closeBtn)

    HKConfigGui.OnEvent("Close", (*) => CloseHotkeyConfig())
    HKConfigGui.Show(Format("w460 h{}", y + 55))
    
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", HKConfigGui.Hwnd, "UInt", 20, "Int*", 1, "UInt", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", HKConfigGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
}

RefreshHotkeyConfig() {
    global HKConfigGui, Hotkeys, HKConfigTexts
    if !IsObject(HKConfigGui)
        return
    for action, txt in HKConfigTexts {
        if IsObject(txt)
            txt.Value := Hotkeys[action]
    }
}

CloseHotkeyConfig(*) {
    global HKConfigGui, HKConfigTexts
    if IsObject(HKConfigGui) {
        try HKConfigGui.Destroy()
    }
    HKConfigGui   := ""
    HKConfigTexts := Map()
}

; ============================================================
;  Захват новой клавиши
; ============================================================

PollHotkeyMods(*) {
    global g_HotkeyCaptureMods
    m := ""
    if (GetKeyState("LControl", "P") || GetKeyState("RControl", "P"))
        m .= "^"
    if (GetKeyState("LAlt", "P") || GetKeyState("RAlt", "P"))
        m .= "!"
    if (GetKeyState("LShift", "P") || GetKeyState("RShift", "P"))
        m .= "+"
    if (GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
        m .= "#"
    if (m != "")
        g_HotkeyCaptureMods := m
}

StartHotkeyCapture(action, *) {
    global g_HotkeyCaptureMods, Hotkeys, HKConfigTexts, ActionLabels

    txtCtrl := HKConfigTexts.Has(action) ? HKConfigTexts[action] : 0
    if IsObject(txtCtrl)
        txtCtrl.Value := "…"

    SetStatus(Format("Нажмите клавишу для '{}' — 5 сек...", ActionLabels[action]), CLR_GOLD)

    g_HotkeyCaptureMods := ""
    SetTimer(PollHotkeyMods, 10)
    Sleep(100)

    ih := InputHook("L1 T5")
    ih.KeyOpt("{All}", "SN")
    ih.KeyOpt("{LControl}{RControl}{LShift}{RShift}{LAlt}{RAlt}{LWin}{RWin}", "I")
    ih.Start()
    ih.Wait()

    SetTimer(PollHotkeyMods, 0)

    if (ih.EndReason = "Timeout") {
        if IsObject(txtCtrl)
            txtCtrl.Value := Hotkeys[action]
        SetStatus("Отменено (таймаут)", CLR_RED)
        return
    }

    rawKey := ih.Input
    if (StrLen(rawKey) > 2 && SubStr(rawKey, 1, 1) = "{" && SubStr(rawKey, -1) = "}")
        rawKey := SubStr(rawKey, 2, StrLen(rawKey) - 2)

    if (rawKey = "" || rawKey ~= "i)^(L|R)?(Control|Ctrl|Alt|Shift|Win)$") {
        if IsObject(txtCtrl)
            txtCtrl.Value := Hotkeys[action]
        SetStatus("Модификатор не может быть отдельной клавишей", CLR_RED)
        return
    }

    mods := g_HotkeyCaptureMods
    if (mods = "") {
        fb := ""
        if (GetKeyState("LControl", "P") || GetKeyState("RControl", "P"))
            fb .= "^"
        if (GetKeyState("LAlt", "P") || GetKeyState("RAlt", "P"))
            fb .= "!"
        if (GetKeyState("LShift", "P") || GetKeyState("RShift", "P"))
            fb .= "+"
        if (GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
            fb .= "#"
        mods := fb
    }

    newHk := mods . rawKey

    if ChangeHotkey(action, newHk) {
        if IsObject(txtCtrl)
            txtCtrl.Value := newHk
        SetStatus(Format("Привязано: '{}' → {}", ActionLabels[action], newHk), CLR_GREEN)
    } else {
        if IsObject(txtCtrl)
            txtCtrl.Value := Hotkeys[action]
    }
}

; ============================================================
;  Захват точки по кнопке (с обратным отсчётом)
; ============================================================

CaptureWithCountdown(index, *) {
    global MyGui
    ReadGuiValues()
    MyGui.Hide()
    Loop 3 {
        remaining := 4 - A_Index
        ToolTip(Format("Захват точки {} через {} сек...", index, remaining))
        Sleep(1000)
    }
    ToolTip()
    MouseGetPos(&mx, &my)
    UpdatePoint(index, mx, my)
    MyGui.Show("NoActivate")
    SetStatus(Format("Точка {} = {}, {}", index, mx, my), CLR_GOLD)
}

; ============================================================
;  Старт / Стоп
; ============================================================

ToggleRun(*) {
    global running, currentIndex, clickCount, StartBtn, Points, MyGui, Hotkeys
    global CLR_CARD, CLR_GREEN, CLR_GOLD, CLR_TEXT_DIM

    if (running) {
        running := false
        SetTimer(DoClick, 0)
        StartBtn.Text := Format("▶ Старт ({})", Hotkeys["toggle"])
        StartBtn.Opt(Format("Background{} c{}", CLR_CARD, CLR_GOLD))
        SetStatus(Format("Остановлено. Всего кликов: {}", clickCount), CLR_TEXT_DIM)
        return
    }

    ReadGuiValues()

    hasAny := false
    Loop 4 {
        p := Points[A_Index]
        if (p.captured || p.x != 0 || p.y != 0) {
            hasAny := true
            break
        }
    }
    if (!hasAny) {
        MsgBox("Сначала захватите хотя бы одну точку (хоткей или кнопка 'Захватить').", "Внимание", "Icon!")
        return
    }

    currentIndex  := 1
    clickCount    := 0
    
    running       := true
    StartBtn.Text := Format("■ Стоп ({})", Hotkeys["toggle"])
    StartBtn.Opt(Format("Background1A3A1A c{}", CLR_GREEN))
    SetStatus("Работает...", CLR_GREEN)

    if WinExist("ahk_exe GTA5.exe") {
        try {
            WinActivate("ahk_exe GTA5.exe")
            WinWaitActive("ahk_exe GTA5.exe", "", 2)
        } catch {
        }
    }

    DoClick()
}

; ============================================================
;  Клик по текущей точке
; ============================================================

DoClick() {
    global running, currentIndex, clickCount, Points, CLR_GOLD, LevelDDL, g_BarrelCount, g_TotalBarrels
    if (!running)
        return

    p := Points[currentIndex]
    MouseMove(p.x, p.y, 0)
    Sleep(20)
    Click("Down")
    Sleep(p.hold)
    Click("Up")

    if (!running)
        return

    clickCount += 1
    SetStatus(Format("Клик №{} — точка {} ({}, {}) — держим {} с, пауза {} с", 
        clickCount, currentIndex, p.x, p.y, FmtSec(p.hold), FmtSec(p.delay)), CLR_GOLD)

    delay := p.delay
    currentIndex += 1
    
    if (currentIndex > 4) {
        currentIndex := 1
        lvl := Integer(LevelDDL.Text)
        earned := (lvl = 3) ? 2 : 1
        g_BarrelCount += earned
        g_TotalBarrels += earned
        UpdateStatsUI()
    }

    SetTimer(DoClick, -Max(delay, 1))
}

; ============================================================
;  Сохранение / загрузка точек
; ============================================================

SaveSettings(*) {
    ReadGuiValues()
    if SaveSettingsSilent()
        SetStatus("Успешно сохранено в autoclicker.ini", CLR_GREEN)
    else
        SetStatus("Ошибка сохранения файла", CLR_RED)
}

SaveSettingsSilent() {
    global Points, LevelDDL, FuelDDL, BonusCB, g_TotalBarrels
    content := ""
    Loop 4 {
        p := Points[A_Index]
        cap := p.captured ? 1 : 0
        content .= Format("Point{}=x:{},y:{},hold:{},delay:{},captured:{}`n", A_Index, p.x, p.y, p.hold, p.delay, cap)
    }
    content .= Format("Level={}`n", LevelDDL.Text)
    content .= Format("Fuel={}`n", FuelDDL.Text)
    content .= Format("Bonus={}`n", BonusCB.Value ? 1 : 0)
    content .= Format("TotalBarrels={}`n", g_TotalBarrels)

    try {
        f := FileOpen(A_ScriptDir "\autoclicker.ini", "w", "UTF-8")
        f.Write(content)
        f.Close()
        return true
    } catch {
        return false
    }
}

LoadSettings(*) {
    global XEdits, YEdits, HoldEdits, DelayEdits, Points
    if (!LoadSettingsSilent()) {
        SetStatus("Файл autoclicker.ini не найден.", CLR_RED)
        return
    }
    Loop 4 {
        XEdits[A_Index].Value     := Points[A_Index].x
        YEdits[A_Index].Value     := Points[A_Index].y
        HoldEdits[A_Index].Value  := FmtSec(Points[A_Index].hold)
        DelayEdits[A_Index].Value := FmtSec(Points[A_Index].delay)
    }
    UpdateStatsUI()
    SetStatus("Настройки успешно загружены", CLR_GREEN)
}

LoadSettingsSilent() {
    global Points, LevelDDL, FuelDDL, BonusCB, g_TotalBarrels
    try {
        file := A_ScriptDir "\autoclicker.ini"
        if (!FileExist(file))
            return false
        content := FileRead(file, "UTF-8")
        for line in StrSplit(content, "`n", "`r") {
            if RegExMatch(line, "^Point(\d)=x:(-?\d+),y:(-?\d+),hold:(\d+),delay:(\d+),captured:(\d+)", &m) {
                idx := Integer(m[1])
                if (idx >= 1 && idx <= 4) {
                    Points[idx].x        := Integer(m[2])
                    Points[idx].y        := Integer(m[3])
                    Points[idx].hold     := Integer(m[4])
                    Points[idx].delay    := Integer(m[5])
                    Points[idx].captured := (Integer(m[6]) = 1)
                }
                continue
            }
            if RegExMatch(line, "^Point(\d)=x:(-?\d+),y:(-?\d+),hold:(\d+),delay:(\d+)", &m) {
                idx := Integer(m[1])
                if (idx >= 1 && idx <= 4) {
                    Points[idx].x        := Integer(m[2])
                    Points[idx].y        := Integer(m[3])
                    Points[idx].hold     := Integer(m[4])
                    Points[idx].delay    := Integer(m[5])
                    Points[idx].captured := (Points[idx].x != 0 || Points[idx].y != 0)
                }
                continue
            }
            if RegExMatch(line, "^Level=(\d)", &m)
                LevelDDL.Choose(Integer(m[1]))
            if RegExMatch(line, "^Fuel=(.+)", &m)
                FuelDDL.Text := Trim(m[1])
            if RegExMatch(line, "^Bonus=(\d)", &m)
                BonusCB.Value := (Integer(m[1]) = 1)
            if RegExMatch(line, "^TotalBarrels=(\d+)", &m)
                g_TotalBarrels := Integer(m[1])
        }
        return true
    } catch {
        return false
    }
}
