#Requires AutoHotkey v2.0
#SingleInstance Force
SetTitleMatchMode(2)

global LAUNCHER_VERSION := "1.3"
global LAUNCHER_UPDATE_URL := "https://raw.githubusercontent.com/Greshnik32/--update/refs/heads/main/updates.txt"

global WorksDir := A_ScriptDir "\works"
global StateFile := A_ScriptDir "\launcher_state.ini"

global MyGui := "", StatusText := ""
global g_WorkCtrls      := []
global g_WatchingWindow := ""
global g_PulsePhase     := 0
global g_LastWorksCount := 0

; Палитра (Графит + Мягкое золото)
global CLR_BG        := "101216"
global CLR_CARD      := "1A1D23"
global CLR_CARD_HOV  := "262A32"
global CLR_GOLD      := "E8B339"
global CLR_GOLD_DIM  := "8C6B1E"
global CLR_TEXT      := "E8E8EC"
global CLR_TEXT_DIM  := "7A7A85"
global CLR_GREEN     := "5EE07C"
global CLR_RED       := "E06060"
global CLR_ICON_BG   := "2E2410"

if !DirExist(WorksDir)
    DirCreate(WorksDir)

SetupTray()
BuildLauncher()

SetTimer(UpdateRunningDots, 1000)
SetTimer(PulseTick, 120)
SetTimer(HoverTick, 60)
SetTimer(WatchWorksFolder, 2000)
SetTimer(() => CheckAllUpdates(true), -4000)

; ============================================================
;  Сетевые хелперы
; ============================================================

FetchUpdate(url) {
    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.Open("GET", url, false)
        whr.Send()
        if (whr.Status = 200)
            return whr.ResponseText
    } catch as e {
        ; сеть недоступна — тихо игнорируем
    }
    return ""
}

; Синхронное скачивание для небольших файлов (работ)
DownloadFile(url, destPath) {
    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.Open("GET", url, false)
        whr.Send()

        if (whr.Status != 200)
            throw Error("HTTP " whr.Status)

        body := whr.ResponseBody
        if !IsObject(body)
            throw Error("Пустой ответ")

        pData  := NumGet(ComObjValue(body) + 8 + A_PtrSize, "Ptr")
        length := body.MaxIndex() + 1

        if (length = 0)
            throw Error("Пустой ответ")

        buf := Buffer(length)
        DllCall("RtlMoveMemory", "Ptr", buf, "Ptr", pData, "Ptr", length)

        f := FileOpen(destPath, "w", "CP0")
        f.RawWrite(buf, length)
        f.Close()
    } catch as e {
        throw Error(e.Message)
    }
}

ParseUpdateFile(text) {
    sections := Map()
    if (text = "")
        return sections

    current := ""
    hasSections := false

    for line in StrSplit(text, "`n", "`r") {
        line := Trim(line)
        if (line = "" || SubStr(line, 1, 1) = ";")
            continue

        if RegExMatch(line, "^\[(.+)\]$", &m) {
            current := Trim(m[1])
            sections[current] := {version: "", url: "", log: ""}
            hasSections := true
            continue
        }

        if !hasSections {
            if !sections.Has("Default")
                sections["Default"] := {version: "", url: "", log: ""}
            current := "Default"
        }

        if (current = "")
            continue

        if RegExMatch(line, "i)^Version=(.+)$", &m)
            sections[current].version := Trim(m[1])
        else if RegExMatch(line, "i)^Url=(.+)$", &m)
            sections[current].url := Trim(m[1])
        else if RegExMatch(line, "i)^Changelog=(.+)$", &m)
            sections[current].log := Trim(m[1])
    }

    return sections
}

FindSection(sections, keys*) {
    for k in keys {
        if (k = "")
            continue
        if sections.Has(k)
            return sections[k]
        for secName, data in sections {
            if (StrLower(secName) = StrLower(k))
                return data
        }
    }
    if sections.Has("Default")
        return sections["Default"]
    return ""
}

; ============================================================
;  Кастомные окна (поверх всех, в стиле лаунчера)
; ============================================================
ShowDialog(text, title := "", isConfirm := false) {
    global CLR_BG, CLR_GOLD, CLR_TEXT, CLR_CARD
    g := Gui("+AlwaysOnTop -Resize -MaximizeBox", title = "" ? "Сообщение" : title)
    g.BackColor := CLR_BG
    g.MarginX := 15
    g.MarginY := 15
    g.SetFont("s10", "Segoe UI")
    g.Add("Text", Format("x-15 y-15 w450 h3 Background{}", CLR_GOLD), "")
    txt := g.Add("Text", Format("x15 y15 w420 h100 Background{} c{}", CLR_BG, CLR_TEXT), text)
    txt.SetFont("s10", "Segoe UI")

    result := ""
    if (isConfirm) {
        btnYes := g.Add("Text", Format("x110 y125 w100 h32 +0x200 +0x100 Center Background{} c{}", CLR_GOLD, CLR_BG), "Да")
        btnYes.SetFont("s10 Bold", "Segoe UI")
        btnYes.OnEvent("Click", (*) => (result := "Yes", g.Destroy()))

        btnNo := g.Add("Text", Format("x240 y125 w100 h32 +0x200 +0x100 Center Background{} c{}", CLR_CARD, CLR_TEXT), "Нет")
        btnNo.SetFont("s10", "Segoe UI")
        btnNo.OnEvent("Click", (*) => (result := "No", g.Destroy()))
    } else {
        btnOk := g.Add("Text", Format("x175 y125 w100 h32 +0x200 +0x100 Center Background{} c{}", CLR_GOLD, CLR_BG), "ОК")
        btnOk.SetFont("s10 Bold", "Segoe UI")
        btnOk.OnEvent("Click", (*) => (result := "OK", g.Destroy()))
    }

    g.OnEvent("Close", (*) => (result := "", g.Destroy()))
    g.OnEvent("Escape", (*) => (result := "", g.Destroy()))

    g.Show("w450 h175 Center")
    try WinSetAlwaysOnTop(1, "ahk_id " g.Hwnd)
    try WinActivate("ahk_id " g.Hwnd)
    WinWaitClose("ahk_id " g.Hwnd)
    return result
}

ShowToast(text, isError := false) {
    global CLR_BG, CLR_GOLD, CLR_GREEN, CLR_RED
    color := isError ? CLR_RED : CLR_GREEN

    tg := Gui("+AlwaysOnTop +ToolWindow -Resize -MaximizeBox", isError ? "Ошибка" : "Готово")
    tg.BackColor := CLR_BG
    tg.MarginX := 15
    tg.MarginY := 15
    tg.SetFont("s10", "Segoe UI")
    tg.Add("Text", Format("x-15 y-15 w430 h3 Background{}", CLR_GOLD), "")
    txt := tg.Add("Text", Format("x15 y15 w400 h50 Background{} c{}", CLR_BG, color), text)
    txt.SetFont("s11 Bold", "Segoe UI")
    tg.Add("Text", Format("x-15 y75 w430 h3 Background{}", CLR_GOLD), "")

    tg.Show("w400 h90 Center")
    try WinSetAlwaysOnTop(1, "ahk_id " tg.Hwnd)
    try WinActivate("ahk_id " tg.Hwnd)
    Sleep(2200)
    try tg.Destroy()
}

; ============================================================
;  Центральная проверка обновлений
; ============================================================

CheckAllUpdates(silent := false) {
    global LAUNCHER_VERSION, LAUNCHER_UPDATE_URL, g_WorkCtrls

    updates := []
    launcherUpd := false
    dbg := []

    ; 1. Лаунчер
    lSections := ParseUpdateFile(FetchUpdate(LAUNCHER_UPDATE_URL))
    lSect := FindSection(lSections, "Launcher", "Лаунчер", "NOVA RP Лаунчер")
    if IsObject(lSect) {
        dbg.Push(Format("Лаунчер: текущая v{}, найдена v{}", LAUNCHER_VERSION, lSect.version))
        if (lSect.version != "" && lSect.url != "" && lSect.version != LAUNCHER_VERSION)
            launcherUpd := {type: "launcher", name: "NOVA RP Лаунчер", old: LAUNCHER_VERSION, new: lSect.version, url: lSect.url, log: lSect.log}
    } else {
        dbg.Push("Лаунчер: секция не найдена в updates.txt")
    }

    ; 2. Работы
    for entry in g_WorkCtrls {
        work := entry.work
        if !(work.HasProp("update_url") && work.update_url != "" && work.HasProp("version") && work.version != "")
            continue

        wSections := ParseUpdateFile(FetchUpdate(work.update_url))
        SplitPath(work.path, , , , &basename)
        wSect := FindSection(wSections, basename, work.name)

        if IsObject(wSect) {
            dbg.Push(Format("{}: текущая v{}, найдена v{}", work.name, work.version, wSect.version))
            if (wSect.version != "" && wSect.url != "" && wSect.version != work.version)
                updates.Push({type: "work", name: work.name, old: work.version, new: wSect.version, url: wSect.url, log: wSect.log, path: work.path, icon: work.icon})
        } else {
            dbg.Push(work.name ": секция не найдена (искали '" basename "')")
        }
    }

    if (launcherUpd || updates.Length > 0) {
        ShowUpdatesCenter(launcherUpd, updates)
    } else if (!silent) {
        msg := "Обновлений нет.`n`nДиагностика:`n"
        for i, v in dbg
            msg .= v "`n"
        ShowDialog(msg, "Проверка обновлений")
    }
}

ShowUpdatesCenter(launcherUpd, updates) {
    global CLR_BG, CLR_CARD, CLR_GOLD, CLR_TEXT, CLR_GREEN

    uGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "Центр обновлений")
    uGui.BackColor := CLR_BG
    uGui.MarginX := 15
    uGui.MarginY := 15
    uGui.SetFont("s10", "Segoe UI")
    uGui.Add("Text", Format("x-15 y-15 w550 h3 Background{}", CLR_GOLD), "")

    t1 := uGui.Add("Text", Format("x15 y15 w500 h30 Background{} c{}", CLR_BG, CLR_GOLD), "🚀 Доступны обновления!")
    t1.SetFont("s14 Bold")

    y := 60

    if IsObject(launcherUpd) {
        uGui.Add("Text", Format("x15 y{} w520 h70 Background{}", y, CLR_CARD), "")
        uGui.Add("Text", Format("x30 y{} w480 h22 Background{} c{}", y+10, CLR_CARD, CLR_TEXT), launcherUpd.name)
        uGui.Add("Text", Format("x30 y{} w480 h18 Background{} c{}", y+35, CLR_CARD, CLR_GREEN), "v" launcherUpd.old "  →  v" launcherUpd.new)

        btn := uGui.Add("Text", Format("x460 y{} w60 h24 +0x200 +0x100 Center Background{} c{}", y+10, CLR_BG, CLR_GOLD), "Обновить")
        btn.OnEvent("Click", (*) => UpdateLauncher(launcherUpd.url, A_ScriptFullPath, uGui))
        y += 80
    }

    for u in updates {
        uGui.Add("Text", Format("x15 y{} w520 h70 Background{}", y, CLR_CARD), "")
        uGui.Add("Text", Format("x30 y{} w480 h22 Background{} c{}", y+10, CLR_CARD, CLR_TEXT), u.icon " " u.name)
        uGui.Add("Text", Format("x30 y{} w480 h18 Background{} c{}", y+35, CLR_CARD, CLR_GREEN), "v" u.old "  →  v" u.new)

        btn := uGui.Add("Text", Format("x460 y{} w60 h24 +0x200 +0x100 Center Background{} c{}", y+10, CLR_BG, CLR_GOLD), "Обновить")
        btn.OnEvent("Click", UpdateWork.Bind(u, uGui))
        y += 80
    }

    y += 10

    if (updates.Length > 0) {
        btnAll := uGui.Add("Text", Format("x15 y{} w250 h40 +0x200 +0x100 Center Background{} c{}", y, CLR_GOLD, CLR_BG), "Обновить все работы")
        btnAll.SetFont("s10 Bold")
        btnAll.OnEvent("Click", UpdateAllWorks.Bind(updates, uGui))
    }

    btnClose := uGui.Add("Text", Format("x285 y{} w250 h40 +0x200 +0x100 Center Background{} c{}", y, CLR_CARD, CLR_TEXT), "Закрыть")
    btnClose.OnEvent("Click", (*) => uGui.Destroy())

    uGui.OnEvent("Close", (*) => uGui.Destroy())
    uGui.Show(Format("w550 h{} Center", y + 60))

    try WinSetAlwaysOnTop(1, "ahk_id " uGui.Hwnd)
    try WinActivate("ahk_id " uGui.Hwnd)
    try WinWaitActive("ahk_id " uGui.Hwnd, "", 1)

    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", uGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", uGui.Hwnd, "UInt", 20, "Int*", 1, "UInt", 4)
}

DownloadWork(u) {
    SplitPath(u.path, , , &ext, &name_no_ext)
    tempFile := A_Temp "\" name_no_ext "_update." ext
    DownloadFile(u.url, tempFile)
    try FileDelete(u.path)
    FileMove(tempFile, u.path)
}

UpdateWork(u, uGui, *) {
    try {
        DownloadWork(u)
        try uGui.Destroy()
        RebuildLauncher()
        ShowToast(u.name " успешно обновлена до v" u.new "!")
    } catch as e {
        ShowToast("Ошибка обновления: " e.Message, true)
    }
}

UpdateAllWorks(updates, uGui, *) {
    success := 0
    errors  := 0
    for u in updates {
        try {
            DownloadWork(u)
            success += 1
        } catch {
            errors += 1
        }
    }
    try uGui.Destroy()
    RebuildLauncher()
    if (errors > 0)
        ShowToast(Format("Обновлено: {}. Ошибок: {}", success, errors), true)
    else
        ShowToast(Format("Все работы успешно обновлены ({})", success))
}

; ============================================================
;  Загрузка лаунчера — async, с прогресс-баром (ИСПРАВЛЕНО)
; ============================================================
UpdateLauncher(dlUrl, targetPath, uGui, *) {
    global CLR_BG, CLR_GOLD, CLR_TEXT

    uGui.Destroy()
    SplitPath(targetPath, , , &ext, &name_no_ext)
    tempFile := A_Temp "\" name_no_ext "_update." ext

    pGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "Загрузка лаунчера...")
    pGui.BackColor := CLR_BG
    pGui.MarginX := 15
    pGui.MarginY := 15
    pGui.SetFont("s10", "Segoe UI")
    pGui.Add("Text", Format("x-15 y-15 w350 h3 Background{}", CLR_GOLD), "")
    statusTxt := pGui.Add("Text", Format("x15 y15 w320 h20 Background{} c{}", CLR_BG, CLR_TEXT), "Подготовка...")
    pBar := pGui.Add("Progress", Format("x15 y45 w320 h20 Background{} c{}", CLR_BG, CLR_GOLD), 0)
    pGui.Show("w350 h80 Center")

    try WinSetAlwaysOnTop(1, "ahk_id " pGui.Hwnd)
    try WinActivate("ahk_id " pGui.Hwnd)
    try WinWaitActive("ahk_id " pGui.Hwnd, "", 1)
    Sleep(150)

    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.Open("GET", dlUrl, true) ; true = асинхронный запрос
        whr.Send()

        startTime := A_TickCount
        timeout   := 60000
        lastPct   := -1
        isFinished := false

        ; Заменен ReadyState на WaitForResponse для 100% совместимости
        while (!isFinished) {
            if (A_TickCount - startTime > timeout) {
                try whr.Abort()
                throw Error("Таймаут загрузки (60 сек)")
            }
            
            try {
                isFinished := whr.WaitForResponse(0.1)
            } catch {
                isFinished := true
            }

            elapsed := (A_TickCount - startTime) / 1000
            pct := elapsed < 12
                ? Round(elapsed / 12 * 85)
                : Min(90, 85 + Round((elapsed - 12) / 20 * 5))
            if (pct != lastPct) {
                pBar.Value := pct
                statusTxt.Value := Format("Скачивание... ~{}%", pct)
                lastPct := pct
            }
            Sleep(80)
        }

        if (whr.Status != 200)
            throw Error("HTTP " whr.Status)

        statusTxt.Value := "Запись файла..."
        pBar.Value := 95
        Sleep(150)

        body := whr.ResponseBody
        if !IsObject(body)
            throw Error("Пустой ответ")

        pData  := NumGet(ComObjValue(body) + 8 + A_PtrSize, "Ptr")
        length := body.MaxIndex() + 1
        if (length = 0)
            throw Error("Пустой ответ")

        buf := Buffer(length)
        DllCall("RtlMoveMemory", "Ptr", buf, "Ptr", pData, "Ptr", length)

        f := FileOpen(tempFile, "w", "CP0")
        f.RawWrite(buf, length)
        f.Close()

        statusTxt.Value := "Готово!"
        pBar.Value := 100
        Sleep(500)
    } catch as e {
        try pGui.Destroy()
        ShowDialog("Ошибка загрузки: " e.Message, "Ошибка")
        return
    }

    try pGui.Destroy()

    ; --- Запуск batch-апдейтера ---
    batFile := A_Temp "\updater_launcher.bat"
    pid := DllCall("GetCurrentProcessId")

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
}

; ============================================================
;  Построение лаунчера
; ============================================================

BuildLauncher() {
    global WorksDir, MyGui, StatusText, g_WorkCtrls, LAUNCHER_VERSION
    global CLR_BG, CLR_CARD, CLR_CARD_HOV, CLR_GOLD, CLR_GOLD_DIM
    global CLR_TEXT, CLR_TEXT_DIM, CLR_ICON_BG, CLR_GREEN, StateFile

    if IsObject(MyGui) {
        try MyGui.Destroy()
    }
    g_WorkCtrls := []

    MyGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "NOVA RP — Панель работ")
    MyGui.BackColor := CLR_BG
    MyGui.MarginX := 0
    MyGui.MarginY := 0

    MyGui.Add("Text", "x0 y0 w620 h3 Background" CLR_GOLD, "")

    logoPath := A_ScriptDir "\logo.png"
    if FileExist(logoPath) {
        MyGui.Add("Picture", "x25 y15 w48 h48 BackgroundTrans", logoPath)
    } else {
        ph := MyGui.Add("Text", "x25 y15 w48 h48 +0x200 Center Background" CLR_ICON_BG, "N")
        ph.SetFont("s24 Bold Italic c" CLR_GOLD, "Segoe UI")
    }

    novaTxt := MyGui.Add("Text", "x80 y15 w110 h32 Background" CLR_BG, "NOVA")
    novaTxt.SetFont("s24 Bold Italic c" CLR_GOLD, "Arial Black")

    rpTxt := MyGui.Add("Text", "x190 y20 w60 h24 Background" CLR_BG, "RP")
    rpTxt.SetFont("s16 Bold c" CLR_TEXT, "Segoe UI")

    subTxt := MyGui.Add("Text", "x83 y48 w400 h16 Background" CLR_BG, "ПАНЕЛЬ УПРАВЛЕНИЯ РАБОТАМИ")
    subTxt.SetFont("s8 Bold c" CLR_GOLD_DIM, "Segoe UI")

    onlineTxt := MyGui.Add("Text", "x320 y26 w150 h18 Background" CLR_BG, "●  СИСТЕМА ГОТОВА")
    onlineTxt.SetFont("s8 Bold c" CLR_GREEN, "Segoe UI")

    updBtn := MyGui.Add("Text", Format("x450 y22 w70 h22 +0x200 Center Background{} c{}", CLR_CARD, CLR_GOLD_DIM), "🔄 Обн.")
    updBtn.SetFont("s8 Bold", "Segoe UI")
    updBtn.OnEvent("Click", (*) => CheckAllUpdates(false))

    verTxt := MyGui.Add("Text", Format("x530 y22 w70 h22 +0x200 Center Background{}", CLR_CARD), "v" LAUNCHER_VERSION)
    verTxt.SetFont("s9 Bold c" CLR_GOLD_DIM, "Segoe UI")

    MyGui.Add("Text", "x0 y75 w620 h1 Background" CLR_GOLD, "")

    works := ScanWorks(WorksDir)
    y := 95

    if (works.Length = 0) {
        t1 := MyGui.Add("Text", Format("x30 y{} w560 h22 Background{}", y, CLR_BG), "Нет работ")
        t1.SetFont("s11 Bold c" CLR_TEXT, "Segoe UI")

        t2 := MyGui.Add("Text", Format("x30 y{} w560 h22 Background{}", y + 30, CLR_BG), WorksDir)
        t2.SetFont("s9 c" CLR_TEXT_DIM, "Segoe UI")
        y += 80
    } else {
        for work in works {
            card := MyGui.Add("Text", Format("x25 y{} w570 h68 +0x100 Background{}", y, CLR_CARD), "")
            card.OnEvent("Click", LaunchWork.Bind(work))
            card.OnEvent("ContextMenu", ShowWorkMenu.Bind(work))

            iconBox := MyGui.Add("Text", Format("x35 y{} w48 h48 +0x200 +0x100 Center Background{}", y + 10, CLR_ICON_BG), work.icon)
            iconBox.SetFont("s20 c" CLR_GOLD, "Segoe UI Emoji")
            iconBox.OnEvent("Click", LaunchWork.Bind(work))
            iconBox.OnEvent("ContextMenu", ShowWorkMenu.Bind(work))

            nameTxt := MyGui.Add("Text", Format("x95 y{} w440 h22 +0x100 Background{}", y + 10, CLR_CARD), work.name)
            nameTxt.SetFont("s11 Bold c" CLR_TEXT, "Segoe UI")
            nameTxt.OnEvent("Click", LaunchWork.Bind(work))
            nameTxt.OnEvent("ContextMenu", ShowWorkMenu.Bind(work))

            descText := work.desc != "" ? work.desc : "Нажмите, чтобы запустить"

            lastRun := IniRead(StateFile, "history", work.name, "")
            if (lastRun != "") {
                ago := DateDiff(A_Now, lastRun, "Minutes")
                tail := (ago < 60) ? ago " мин назад" : Floor(ago/60) " ч назад"
                descText .= (descText != "" ? " · " : "") "🕒 " tail
            }

            descTxt := MyGui.Add("Text", Format("x95 y{} w440 h18 +0x100 Background{}", y + 38, CLR_CARD), descText)
            descTxt.SetFont("s9 c" CLR_TEXT_DIM, "Segoe UI")
            descTxt.OnEvent("Click", LaunchWork.Bind(work))
            descTxt.OnEvent("ContextMenu", ShowWorkMenu.Bind(work))

            dotTxt := MyGui.Add("Text", Format("x558 y{} w24 h24 +0x200 +0x100 Center Background{}", y + 22, CLR_CARD), "●")
            dotTxt.SetFont("s14 c" CLR_TEXT_DIM, "Segoe UI")
            dotTxt.OnEvent("Click", LaunchWork.Bind(work))
            dotTxt.OnEvent("ContextMenu", ShowWorkMenu.Bind(work))

            g_WorkCtrls.Push({
                work: work, card: card, iconBox: iconBox, nameTxt: nameTxt,
                descTxt: descTxt, dotTxt: dotTxt, baseY: y, isHover: false
            })
            y += 78
        }
    }

    y += 8

    folderBtn := MyGui.Add("Text", Format("x25 y{} w155 h36 +0x200 +0x100 Center Background{}", y, CLR_CARD), "📂   Папка")
    folderBtn.SetFont("s10 Bold c" CLR_GOLD, "Segoe UI Emoji")
    folderBtn.OnEvent("Click", OpenWorksFolder)

    refreshBtn := MyGui.Add("Text", Format("x190 y{} w155 h36 +0x200 +0x100 Center Background{}", y, CLR_CARD), "🔄   Обновить")
    refreshBtn.SetFont("s10 Bold c" CLR_GOLD, "Segoe UI Emoji")
    refreshBtn.OnEvent("Click", RebuildLauncher)

    y += 48

    StatusText := MyGui.Add("Text", Format("x30 y{} w560 h18 Background{}", y, CLR_BG), "Готов · Найдено работ: " works.Length)
    StatusText.SetFont("s9 c" CLR_TEXT_DIM, "Segoe UI")

    y += 24

    pathTxt := MyGui.Add("Text", Format("x30 y{} w560 h16 Background{}", y, CLR_BG), "📁  " WorksDir)
    pathTxt.SetFont("s8 c" CLR_TEXT_DIM, "Segoe UI")

    y += 24

    MyGui.Add("Text", Format("x0 y{} w620 h3 Background{}", y, CLR_GOLD), "")
    y += 10

    authorTxt := MyGui.Add("Text", Format("x0 y{} w620 h16 Center Background{} c{}", y, CLR_BG, CLR_GOLD_DIM), "Автор: GRESHNIK32")
    authorTxt.SetFont("s9 Bold", "Segoe UI")
    y += 24

    MyGui.OnEvent("Close", (*) => SaveWinPos())
    MyGui.OnEvent("Escape", (*) => MyGui.Hide())

    sx := IniRead(StateFile, "win", "x", "")
    sy := IniRead(StateFile, "win", "y", "")
    posOpt := (sx != "" && sy != "") ? "x" sx " y" sy : "Center"

    MyGui.Show(Format("w620 h{} {}", y, posOpt))

    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", MyGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
    try DllCall("Shell32\DragAcceptFiles", "Ptr", MyGui.Hwnd, "Int", 1)

    UpdateRunningDots()
}

; ============================================================
;  Эффекты и анимации
; ============================================================

HoverTick(*) {
    global g_WorkCtrls, CLR_CARD, CLR_CARD_HOV
    static lastHover := -1
    MouseGetPos(, , , &ctrlHwnd, 2)
    newHover := -1

    for i, e in g_WorkCtrls {
        try {
            if (e.card.Hwnd = ctrlHwnd || e.iconBox.Hwnd = ctrlHwnd || e.nameTxt.Hwnd = ctrlHwnd
                || e.descTxt.Hwnd = ctrlHwnd || e.dotTxt.Hwnd = ctrlHwnd) {
                newHover := i
                break
            }
        }
    }

    if (newHover = lastHover)
        return

    if (lastHover >= 1 && lastHover <= g_WorkCtrls.Length)
        SetCardBg(g_WorkCtrls[lastHover], CLR_CARD)

    if (newHover >= 1)
        SetCardBg(g_WorkCtrls[newHover], CLR_CARD_HOV)

    lastHover := newHover
}

SetCardBg(e, color) {
    e.card.Opt("Background" color)
    e.nameTxt.Opt("Background" color)
    e.descTxt.Opt("Background" color)
    e.dotTxt.Opt("Background" color)
}

PulseTick(*) {
    global g_PulsePhase, g_WorkCtrls, CLR_GREEN
    g_PulsePhase := Mod(g_PulsePhase + 1, 8)
    size := (g_PulsePhase < 4) ? "s15" : "s13"
    for e in g_WorkCtrls {
        try {
            wTitle := RTrim(Trim(e.work.window), ".")
            if (wTitle = "" || !WinExist(wTitle))
                continue
            e.dotTxt.SetFont(size " c" CLR_GREEN, "Segoe UI")
        }
    }
}

WatchWorksFolder(*) {
    global WorksDir, g_LastWorksCount
    c := 0
    Loop Files, WorksDir "\*.ahk", "F"
        c++
    if (g_LastWorksCount = 0) {
        g_LastWorksCount := c
        return
    }
    if (c != g_LastWorksCount) {
        g_LastWorksCount := c
        RebuildLauncher()
    }
}

; ============================================================
;  Системные фичи (Трей, Drag&Drop)
; ============================================================

SetupTray() {
    A_IconTip := "NOVA RP — панель работ"
    A_TrayMenu.Delete()
    A_TrayMenu.Add("Показать панель", (*) => ToggleLauncher())
    A_TrayMenu.Add("Папка works",    (*) => Run(WorksDir))
    A_TrayMenu.Add("Обновить",       (*) => RebuildLauncher())
    A_TrayMenu.Add()
    A_TrayMenu.Add("Выход",          (*) => ExitApp())
    A_TrayMenu.Default := "Показать панель"

    Hotkey("^!n", ToggleLauncher)
}

ToggleLauncher(*) {
    global MyGui
    if DllCall("IsWindowVisible", "Ptr", MyGui.Hwnd) {
        try DllCall("AnimateWindow", "Ptr", MyGui.Hwnd, "UInt", 150, "UInt", 0x80000|0x10000)
        MyGui.Hide()
    } else {
        MyGui.Show()
        WinActivate("ahk_id " MyGui.Hwnd)
        try DllCall("AnimateWindow", "Ptr", MyGui.Hwnd, "UInt", 150, "UInt", 0x80000)
    }
}

WM_DROPFILES(wParam, *) {
    global WorksDir
    count := DllCall("Shell32\DragQueryFileW", "Ptr", wParam, "UInt", 0xFFFFFFFF, "Ptr", 0, "UInt", 0)
    Loop count {
        i := A_Index - 1
        len := DllCall("Shell32\DragQueryFileW", "Ptr", wParam, "UInt", i, "Ptr", 0, "UInt", 0)
        buf := Buffer((len+1)*2)
        DllCall("Shell32\DragQueryFileW", "Ptr", wParam, "UInt", i, "Ptr", buf, "UInt", len+1)
        src := StrGet(buf, "UTF-16")
        SplitPath(src, &name, , &ext)
        if (ext = "ahk") {
            dst := WorksDir "\" name
            try FileCopy(src, dst, false)
        }
    }
    DllCall("Shell32\DragFinish", "Ptr", wParam)
    RebuildLauncher()
}
OnMessage(0x0233, WM_DROPFILES)

SaveWinPos() {
    global MyGui, StateFile
    try {
        WinGetPos(&wx, &wy, , , "ahk_id " MyGui.Hwnd)
        IniWrite(wx, StateFile, "win", "x")
        IniWrite(wy, StateFile, "win", "y")
    }
    MyGui.Hide()
}

; ============================================================
;  Сканирование и Меню (ПКМ)
; ============================================================

ScanWorks(dir) {
    results := []
    Loop Files, dir "\*.ahk", "F" {
        fullPath := A_LoopFileFullPath
        name := SubStr(A_LoopFileName, 1, -4)
        window := "", icon := "", desc := "", version := "", update_url := ""
        try {
            content := FileRead(fullPath, "UTF-8")
            if RegExMatch(content, "`am)^\s*;\s*@icon\s*:\s*(.+?)\s*$", &m)
                icon := Trim(m[1])
            if RegExMatch(content, "`am)^\s*;\s*@name\s*:\s*(.+?)\s*$", &m) {
                rawName := Trim(m[1])
                if (icon = "" && RegExMatch(rawName, "^([\p{So}\p{Sk}]+)\s*(.+)$", &em)) {
                    icon := em[1], name := Trim(em[2])
                } else name := rawName
            }
            if RegExMatch(content, "`am)^\s*;\s*@window\s*:\s*(.+?)\s*$", &m)
                window := RTrim(Trim(m[1]), ".")
            if RegExMatch(content, "`am)^\s*;\s*@desc\s*:\s*(.+?)\s*$", &m)
                desc := Trim(m[1])
            if RegExMatch(content, "`am)^\s*;\s*@version\s*:\s*(.+?)\s*$", &m)
                version := Trim(m[1])
            if RegExMatch(content, "`am)^\s*;\s*@update_url\s*:\s*(.+?)\s*$", &m)
                update_url := Trim(m[1])
        }
        if (icon = "")
            icon := "📄"
        results.Push({name: name, path: fullPath, window: window, icon: icon, desc: desc, version: version, update_url: update_url})
    }
    return results
}

ShowWorkMenu(work, *) {
    global StateFile
    m := Menu()
    m.Add("▶  Запустить",          (*) => LaunchWork(work))
    m.Add("📝  Редактировать",     (*) => Run('notepad.exe "' work.path '"'))
    m.Add("📂  Показать в папке",  (*) => Run('explorer.exe /select,"' work.path '"'))

    wTitle := RTrim(Trim(work.window), ".")
    if (wTitle != "" && WinExist(wTitle))
        m.Add("⏹  Закрыть работу", (*) => WinClose(wTitle))

    m.Add()
    m.Add("❌  Удалить",            DeleteWork.Bind(work))
    MouseGetPos(&mx, &my)
    m.Show(mx, my)
}

DeleteWork(work, *) {
    if (ShowDialog("Удалить файл «" work.name "»?", "Подтверждение", true) = "Yes")
        try FileDelete(work.path)
    RebuildLauncher()
}

; ============================================================
;  Запуск / Скрытие / Отслеживание
; ============================================================

LaunchWork(work, *) {
    global StatusText, g_WatchingWindow, StateFile

    if !IsObject(StatusText)
        return

    StatusText.Value := "⏳  Запуск: " work.name " ..."
    wTitle := RTrim(Trim(work.window), ".")

    if !FileExist(work.path) {
        StatusText.Value := "✕  Файл не найден: " work.path
        return
    }

    if (wTitle != "" && WinExist(wTitle)) {
        try {
            WinActivate(wTitle)
            StatusText.Value := "→  Активировано: " work.name
            IniWrite(A_Now, StateFile, "history", work.name)
            HideLauncherAndWatch(wTitle)
            return
        }
    }

    launchedPid := 0, launched := false

    if FileExist(A_AhkPath) {
        try {
            Run('"' A_AhkPath '" "' work.path '"', , , &launchedPid)
            launched := true
        }
    }
    if !launched {
        try {
            Run(work.path, , , &launchedPid)
            launched := true
        }
    }
    if !launched {
        try {
            Run('explorer.exe "' work.path '"')
            launched := true
        } catch as e {
            StatusText.Value := "✕  Не удалось запустить: " e.Message
            return
        }
    }

    StatusText.Value := "▶  Запущено: " work.name
    IniWrite(A_Now, StateFile, "history", work.name)

    watchTitle := ""
    if (wTitle != "") {
        if WinExist(wTitle) || WinWait(wTitle, , 3)
            watchTitle := wTitle
    }
    if (watchTitle = "" && launchedPid > 0) {
        if WinWait("ahk_pid " launchedPid, , 3)
            watchTitle := WinGetTitle("ahk_pid " launchedPid)
    }

    if (watchTitle = "") {
        StatusText.Value := "▶  Запущено: " work.name " (без отслеживания)"
        return
    }

    HideLauncherAndWatch(watchTitle)
}

HideLauncherAndWatch(title) {
    global MyGui, g_WatchingWindow
    if (title = "" || !IsObject(MyGui))
        return
    g_WatchingWindow := title

    try DllCall("AnimateWindow", "Ptr", MyGui.Hwnd, "UInt", 180, "UInt", 0x80000 | 0x10000)
    MyGui.Hide()
    SetTimer(WatchWorkClose, 500)
}

WatchWorkClose(*) {
    global MyGui, StatusText, g_WatchingWindow
    if (g_WatchingWindow = "") {
        SetTimer(WatchWorkClose, 0)
        return
    }
    if !WinExist(g_WatchingWindow) {
        g_WatchingWindow := ""
        SetTimer(WatchWorkClose, 0)
        if IsObject(MyGui) {
            try MyGui.Show()
            try DllCall("AnimateWindow", "Ptr", MyGui.Hwnd, "UInt", 180, "UInt", 0x80000)
        }
        if IsObject(StatusText)
            StatusText.Value := "Готов · Работа закрыта"
        UpdateRunningDots()
    }
}

UpdateRunningDots(*) {
    global g_WorkCtrls, CLR_GREEN, CLR_TEXT_DIM
    for entry in g_WorkCtrls {
        try {
            if !IsObject(entry) || !IsObject(entry.dotTxt) || !IsObject(entry.work)
                continue
            wTitle := RTrim(Trim(entry.work.window), ".")
            if (wTitle = "")
                continue
            isRunning := WinExist(wTitle) ? true : false
            entry.dotTxt.SetFont("s14 c" (isRunning ? CLR_GREEN : CLR_TEXT_DIM), "Segoe UI")
        }
    }
}

; ============================================================
;  Кнопки панели
; ============================================================

OpenWorksFolder(*) {
    global WorksDir
    Run(WorksDir)
}

RebuildLauncher(*) {
    global MyGui, g_LastWorksCount
    g_LastWorksCount := 0

    isVis := false
    if IsObject(MyGui) {
        try isVis := DllCall("IsWindowVisible", "Ptr", MyGui.Hwnd)
        try MyGui.Destroy()
        MyGui := ""
    }

    BuildLauncher()

    if IsObject(MyGui) && (!isVis) {
        try MyGui.Hide()
    }
}
