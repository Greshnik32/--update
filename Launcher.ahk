#Requires AutoHotkey v2.0
#SingleInstance Force
SetTitleMatchMode(2)

global LAUNCHER_VERSION := "2.0"
global LAUNCHER_UPDATE_URL := "https://raw.githubusercontent.com/Greshnik32/--update/refs/heads/main/updates.txt"

global WorksDir := A_ScriptDir "\works"
global StateFile := A_ScriptDir "\launcher_state.ini"
global BackupDir := WorksDir "\backup"
if !DirExist(BackupDir)
    DirCreate(BackupDir)

global MyGui := "", StatusText := ""
global g_WorkCtrls      := []
global g_LastWorksCount := 0
global g_LogEdit        := ""
global g_SearchEdit     := ""
global g_LogVisible     := false
global g_GameWasRunning := false

; Палитра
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

; ============================================================
;  Инициализация
; ============================================================
SetupTray()
BuildLauncher()

SetTimer(UpdateRunningDots, 1000)
SetTimer(HoverTick, 50)
SetTimer(WatchWorksFolder, 2000)
SetTimer(CheckGameRunning, 3000)
SetTimer(() => CheckAllUpdates(true), -4000)

; Запуск автостарта
RunAutoStartWorks()

; ============================================================
;  Кастомное перетаскивание окна (-Caption)
; ============================================================
OnMessage(0x0201, WM_LBUTTONDOWN)
WM_LBUTTONDOWN(wParam, lParam, msg, hwnd) {
    global MyGui
    if (hwnd != MyGui.Hwnd) {
        ; Позволяем перетаскивать только за верхнюю панель (y < 80)
        MouseGetPos(,,,&ctrlHwnd)
        if (ctrlHwnd == MyGui.Hwnd) {
            CoordMode "Mouse", "Client"
            MouseGetPos(&mx, &my)
            if (my < 80)
                PostMessage(0xA1, 2, 0, , "ahk_id " hwnd)
        }
    }
}

; ============================================================
;  Сетевые хелперы
; ============================================================
FetchUpdate(url) {
    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.Open("GET", url, false)
        whr.Send()
        if (whr.Status = 200) {
            return whr.ResponseText
        }
    } catch as e {}
    return ""
}

DownloadFile(url, destPath) {
    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.Open("GET", url, false)
        whr.Send()
        
        if (whr.Status != 200) {
            throw Error("HTTP " whr.Status)
        }

        body := whr.ResponseBody
        if !IsObject(body) {
            throw Error("Пустой ответ")
        }

        pData  := NumGet(ComObjValue(body) + 8 + A_PtrSize, "Ptr")
        length := body.MaxIndex() + 1
        if (length = 0) {
            throw Error("Пустой ответ")
        }

        buf := Buffer(length)
        DllCall("RtlMoveMemory", "Ptr", buf, "Ptr", pData, "Ptr", length)

        f := FileOpen(destPath, "w", "CP0")
        f.RawWrite(buf, length)
        f.Close()
    } catch as e {
        throw Error(e.Message)
    }
}

; ============================================================
;  Логирование и Диалоги
; ============================================================
AddLog(msg) {
    global g_LogEdit
    if !IsObject(g_LogEdit) {
        return
    }
    time := FormatTime(A_Now, "HH:mm:ss")
    current := g_LogEdit.Value
    g_LogEdit.Value := current "[" time "] " msg "`r`n"
    ; Скролл вниз
    SendMessage(0x115, 7, 0, g_LogEdit)
}

ShowDialog(text, title := "", isConfirm := false) {
    global CLR_BG, CLR_GOLD, CLR_TEXT, CLR_CARD
    g := Gui("+AlwaysOnTop -Caption +Border", title = "" ? "Сообщение" : title)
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
        btnNo.OnEvent("Click", (*) => (result := "No", g.Destroy()))
    } else {
        btnOk := g.Add("Text", Format("x175 y125 w100 h32 +0x200 +0x100 Center Background{} c{}", CLR_GOLD, CLR_BG), "ОК")
        btnOk.OnEvent("Click", (*) => (result := "OK", g.Destroy()))
    }
    g.OnEvent("Close", (*) => (result := "", g.Destroy()))
    g.Show("w450 h175 Center")
    try WinSetAlwaysOnTop(1, "ahk_id " g.Hwnd)
    WinWaitClose("ahk_id " g.Hwnd)
    return result
}

ShowToast(text, isError := false) {
    global CLR_BG, CLR_GOLD, CLR_GREEN, CLR_RED
    color := isError ? CLR_RED : CLR_GREEN
    tg := Gui("+AlwaysOnTop +ToolWindow -Caption +Border")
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
    Sleep(2500)
    try tg.Destroy()
}

; ============================================================
;  Построение интерфейса
; ============================================================
BuildLauncher() {
    global WorksDir, MyGui, StatusText, g_WorkCtrls, LAUNCHER_VERSION
    global CLR_BG, CLR_CARD, CLR_CARD_HOV, CLR_GOLD, CLR_GOLD_DIM, CLR_TEXT, CLR_TEXT_DIM, CLR_ICON_BG, CLR_GREEN
    global g_LogEdit, g_SearchEdit, g_LogVisible

    if IsObject(MyGui) {
        try MyGui.Destroy()
    }
    g_WorkCtrls := []

    ; Окно без рамки (-Caption), с границей (+Border)
    MyGui := Gui("-Caption +Border +AlwaysOnTop", "NOVA RP — Панель работ")
    MyGui.BackColor := CLR_BG
    MyGui.MarginX := 0
    MyGui.MarginY := 0

    ; Фоновая картинка (если существует bg.png)
    if FileExist(A_ScriptDir "\bg.png") {
        MyGui.Add("Picture", "x0 y0 w620 h700", A_ScriptDir "\bg.png")
    } else if FileExist(A_ScriptDir "\bg.jpg") {
        MyGui.Add("Picture", "x0 y0 w620 h700", A_ScriptDir "\bg.jpg")
    }

    ; Верхняя панель (Кастомный заголовок)
    MyGui.Add("Text", "x0 y0 w620 h3 Background" CLR_GOLD, "")
    
    ; Кнопка закрытия и сворачивания
    closeBtn := MyGui.Add("Text", Format("x585 y5 w25 h25 +0x200 Center Background{} c{}", CLR_BG, CLR_RED), "✕")
    closeBtn.SetFont("s12 Bold", "Segoe UI")
    closeBtn.OnEvent("Click", (*) => ExitApp())
    
    minBtn := MyGui.Add("Text", Format("x555 y5 w25 h25 +0x200 Center Background{} c{}", CLR_BG, CLR_TEXT), "—")
    minBtn.SetFont("s12 Bold", "Segoe UI")
    minBtn.OnEvent("Click", (*) => MyGui.Minimize())

    ; Логотип и шапка
    MyGui.Add("Text", "x20 y15 w48 h48 +0x200 Center Background" CLR_ICON_BG, "N").SetFont("s24 Bold Italic c" CLR_GOLD, "Segoe UI")
    MyGui.Add("Text", "x75 y15 w110 h32 Background" CLR_BG, "NOVA").SetFont("s24 Bold Italic c" CLR_GOLD, "Arial Black")
    MyGui.Add("Text", "x185 y20 w60 h24 Background" CLR_BG, "RP").SetFont("s16 Bold c" CLR_TEXT, "Segoe UI")
    MyGui.Add("Text", "x78 y48 w400 h16 Background" CLR_BG, "ПАНЕЛЬ УПРАВЛЕНИЯ РАБОТАМИ").SetFont("s8 Bold c" CLR_GOLD_DIM, "Segoe UI")
    
    verTxt := MyGui.Add("Text", Format("x530 y22 w70 h22 +0x200 Center Background{} c{}", CLR_CARD, CLR_GOLD_DIM), "v" LAUNCHER_VERSION)
    verTxt.SetFont("s9 Bold", "Segoe UI")

    updBtn := MyGui.Add("Text", Format("x450 y22 w70 h22 +0x200 +0x100 Center Background{} c{}", CLR_CARD, CLR_GOLD), "🔄 Обн.")
    updBtn.OnEvent("Click", (*) => CheckAllUpdates(false))

    MyGui.Add("Text", "x0 y75 w620 h1 Background" CLR_GOLD, "")

    ; Поиск
    MyGui.Add("Text", Format("x20 y90 w50 Background{} c{}", CLR_BG, CLR_TEXT), "🔍")
    g_SearchEdit := MyGui.Add("Edit", Format("x45 y88 w250 h24 -E0x200 Background{} c{}", CLR_CARD, CLR_TEXT), "")
    g_SearchEdit.OnEvent("Change", (*) => FilterWorks())

    ; Список работ
    works := ScanWorks(WorksDir)
    y := 120

    if (works.Length = 0) {
        MyGui.Add("Text", Format("x25 y{} w570 Center Background{} c{}", y, CLR_CARD, CLR_TEXT_DIM), "Список работ пуст").SetFont("s12")
        y += 60
    } else {
        for work in works {
            card := MyGui.Add("Text", Format("x25 y{} w570 h68 +0x100 Background{}", y, CLR_CARD), "")
            iconBox := MyGui.Add("Text", Format("x35 y{} w48 h48 +0x200 +0x100 Center Background{}", y + 10, CLR_ICON_BG), work.icon)
            iconBox.SetFont("s20 c" CLR_GOLD, "Segoe UI Emoji")
            nameTxt := MyGui.Add("Text", Format("x95 y{} w380 h22 +0x100 Background{}", y + 10, CLR_CARD), work.name)
            nameTxt.SetFont("s11 Bold c" CLR_TEXT, "Segoe UI")
            
            descText := work.desc != "" ? work.desc : "Нажмите для запуска"
            descTxt := MyGui.Add("Text", Format("x95 y{} w380 h18 +0x100 Background{}", y + 38, CLR_CARD), descText)
            descTxt.SetFont("s9 c" CLR_TEXT_DIM, "Segoe UI")

            ; Чекбокс автостарта
            isAuto := IniRead(StateFile, "autostart", work.name, "0")
            autoCB := MyGui.Add("Checkbox", Format("x480 y{} w50 h20 Background{} c{}", y + 35, CLR_CARD, CLR_TEXT_DIM), "Авто")
            if (isAuto = "1") {
                autoCB.Value := 1
            }
            autoCB.OnEvent("Click", (*) => ToggleAutoStart(work.name, autoCB.Value))

            ; Кнопка Запустить
            runBtn := MyGui.Add("Text", Format("x535 y{} w50 h24 +0x200 +0x100 Center Background{} c{}", y + 10, CLR_ICON_BG, CLR_GOLD), "▶")
            runBtn.OnEvent("Click", LaunchWork.Bind(work))

            ; Обработчики наведения и ПКМ
            for ctrl in [card, iconBox, nameTxt, descTxt] {
                ctrl.OnEvent("Click", LaunchWork.Bind(work))
                ctrl.OnEvent("ContextMenu", ShowWorkMenu.Bind(work))
            }
            
            g_WorkCtrls.Push({work: work, card: card, iconBox: iconBox, nameTxt: nameTxt, descTxt: descTxt, y: y})
            y += 78
        }
    }

    ; Нижняя панель
    yBottom := y + 10
    MyGui.Add("Text", Format("x0 y{} w620 h1 Background{}", yBottom, CLR_GOLD), "")

    folderBtn := MyGui.Add("Text", Format("x25 y{} w140 h32 +0x200 +0x100 Center Background{} c{}", yBottom + 10, CLR_CARD, CLR_GOLD), "📂 Папка")
    folderBtn.OnEvent("Click", OpenWorksFolder)

    logToggle := MyGui.Add("Text", Format("x175 y{} w140 h32 +0x200 +0x100 Center Background{} c{}", yBottom + 10, CLR_CARD, CLR_TEXT), "📜 Логи")
    logToggle.OnEvent("Click", ToggleLog)

    ; Панель логов (скрыта по умолчанию)
    g_LogEdit := MyGui.Add("Edit", Format("x25 y{} w570 h100 -E0x200 Background{} c{} ReadOnly", yBottom + 50, CLR_BG, CLR_TEXT), "")
    g_LogEdit.SetFont("s9 Consolas")
    g_LogEdit.Visible := false

    StatusText := MyGui.Add("Text", Format("x25 y{} w570 h18 Background{} c{}", yBottom + 50, CLR_BG, CLR_TEXT_DIM), "Готов · Найдено: " works.Length)
    StatusText.SetFont("s9", "Segoe UI")

    MyGui.OnEvent("Close", (*) => SaveWinPos())
    
    ; Загрузка позиции
    sx := IniRead(StateFile, "win", "x", "")
    sy := IniRead(StateFile, "win", "y", "")
    posOpt := (sx != "" && sy != "") ? "x" sx " y" sy : "Center"

    MyGui.Show(Format("w620 h{} {}", yBottom + 80, posOpt))
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", MyGui.Hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
    try DllCall("Shell32\DragAcceptFiles", "Ptr", MyGui.Hwnd, "Int", 1)
    
    AddLog("Лаунчер запущен")
    UpdateRunningDots()
    FilterWorks() ; Применяем поиск и сортировку (избранное вверх)
}

; ============================================================
;  Логика фильтрации и избранного
; ============================================================
FilterWorks() {
    global g_SearchEdit, g_WorkCtrls
    query := g_SearchEdit.Value
    for i, entry in g_WorkCtrls {
        if (query = "" || InStr(entry.work.name, query) || InStr(entry.work.desc, query)) {
            entry.card.Visible := true
            entry.iconBox.Visible := true
            entry.nameTxt.Visible := true
            entry.descTxt.Visible := true
        } else {
            entry.card.Visible := false
            entry.iconBox.Visible := false
            entry.nameTxt.Visible := false
            entry.descTxt.Visible := false
        }
    }
}

ToggleAutoStart(workName, isChecked) {
    IniWrite(isChecked, StateFile, "autostart", workName)
    AddLog((isChecked ? "Добавлен в автостарт: " : "Удален из автостарта: ") workName)
}

RunAutoStartWorks() {
    global g_WorkCtrls
    for entry in g_WorkCtrls {
        isAuto := IniRead(StateFile, "autostart", entry.work.name, "0")
        if (isAuto = "1") {
            Sleep(1000)
            LaunchWork(entry.work)
        }
    }
}

; ============================================================
;  Работа с файлами и обновления
; ============================================================
ParseUpdateFile(text) {
    sections := Map()
    if (text = "") {
        return sections
    }
    current := "", hasSections := false
    for line in StrSplit(text, "`n", "`r") {
        line := Trim(line)
        if (line = "" || SubStr(line, 1, 1) = ";") {
            continue
        }
        if RegExMatch(line, "^\[(.+)\]$", &m) {
            current := Trim(m[1])
            sections[current] := {version: "", url: ""}
            hasSections := true
            continue
        }
        if !hasSections {
            if !sections.Has("Default") {
                sections["Default"] := {version: "", url: ""}
            }
            current := "Default"
        }
        if (current = "") {
            continue
        }
        if RegExMatch(line, "i)^Version=(.+)$", &m) {
            sections[current].version := Trim(m[1])
        } else if RegExMatch(line, "i)^Url=(.+)$", &m) {
            sections[current].url := Trim(m[1])
        }
    }
    return sections
}

FindSection(sections, keys*) {
    for k in keys {
        if (k = "") {
            continue
        }
        if sections.Has(k) {
            return sections[k]
        }
    }
    return ""
}

CheckAllUpdates(silent := false) {
    global LAUNCHER_VERSION, LAUNCHER_UPDATE_URL, g_WorkCtrls
    updates := []
    launcherUpd := false
    AddLog("Проверка обновлений...")

    lSections := ParseUpdateFile(FetchUpdate(LAUNCHER_UPDATE_URL))
    lSect := FindSection(lSections, "Launcher", "Лаунчер")
    if IsObject(lSect) && (lSect.version != "" && lSect.url != "" && lSect.version != LAUNCHER_VERSION) {
        launcherUpd := {type: "launcher", name: "NOVA RP Лаунчер", old: LAUNCHER_VERSION, new: lSect.version, url: lSect.url}
    }

    for entry in g_WorkCtrls {
        work := entry.work
        if !(work.HasProp("update_url") && work.update_url != "" && work.version != "") {
            continue
        }
        wSections := ParseUpdateFile(FetchUpdate(work.update_url))
        SplitPath(work.path, , , , &basename)
        wSect := FindSection(wSections, basename, work.name)
        if IsObject(wSect) && (wSect.version != "" && wSect.url != "" && wSect.version != work.version) {
            updates.Push({type: "work", name: work.name, old: work.version, new: wSect.version, url: wSect.url, path: work.path, icon: work.icon})
        }
    }

    if (launcherUpd || updates.Length > 0) {
        ShowUpdatesCenter(launcherUpd, updates)
    } else if (!silent) {
        ShowDialog("Обновлений нет.", "Проверка обновлений")
        AddLog("Обновлений не найдено")
    }
}

ShowUpdatesCenter(launcherUpd, updates) {
    global CLR_BG, CLR_CARD, CLR_GOLD, CLR_TEXT, CLR_GREEN
    uGui := Gui("+AlwaysOnTop -Caption +Border", "Центр обновлений")
    uGui.BackColor := CLR_BG
    uGui.MarginX := 15, uGui.MarginY := 15
    uGui.Add("Text", Format("x-15 y-15 w550 h3 Background{}", CLR_GOLD), "")
    uGui.Add("Text", Format("x15 y15 w500 h30 Background{} c{}", CLR_BG, CLR_GOLD), "🚀 Доступны обновления!").SetFont("s14 Bold")
    y := 60
    
    if IsObject(launcherUpd) {
        uGui.Add("Text", Format("x15 y{} w520 h70 Background{}", y, CLR_CARD), "")
        uGui.Add("Text", Format("x30 y{} w480 h22 Background{} c{}", y+10, CLR_CARD, CLR_TEXT), launcherUpd.name)
        uGui.Add("Text", Format("x30 y{} w480 h18 Background{} c{}", y+35, CLR_CARD, CLR_GREEN), "v" launcherUpd.old "  →  v" launcherUpd.new)
        btn := uGui.Add("Text", Format("x460 y{} w60 h24 +0x200 Center Background{} c{}", y+10, CLR_BG, CLR_GOLD), "Обн.")
        btn.OnEvent("Click", (*) => UpdateLauncher(launcherUpd.url, A_ScriptFullPath, uGui))
        y += 80
    }
    for u in updates {
        uGui.Add("Text", Format("x15 y{} w520 h70 Background{}", y, CLR_CARD), "")
        uGui.Add("Text", Format("x30 y{} w480 h22 Background{} c{}", y+10, CLR_CARD, CLR_TEXT), u.icon " " u.name)
        uGui.Add("Text", Format("x30 y{} w480 h18 Background{} c{}", y+35, CLR_CARD, CLR_GREEN), "v" u.old "  →  v" u.new)
        btn := uGui.Add("Text", Format("x460 y{} w60 h24 +0x200 Center Background{} c{}", y+10, CLR_BG, CLR_GOLD), "Обн.")
        btn.OnEvent("Click", UpdateWork.Bind(u, uGui))
        y += 80
    }
    btnClose := uGui.Add("Text", Format("x175 y{} w200 h40 +0x200 Center Background{} c{}", y+10, CLR_CARD, CLR_TEXT), "Закрыть")
    btnClose.OnEvent("Click", (*) => uGui.Destroy())
    uGui.Show(Format("w550 h{} Center", y + 70))
    try WinSetAlwaysOnTop(1, "ahk_id " uGui.Hwnd)
}

DownloadWork(u) {
    SplitPath(u.path, , , &ext, &name_no_ext)
    tempFile := A_Temp "\" name_no_ext "_update." ext
    
    ; Бэкап
    backupFile := BackupDir "\" name_no_ext "_" FormatTime(A_Now, "yyyyMMdd_HHmmss") "." ext
    try FileCopy(u.path, backupFile)

    DownloadFile(u.url, tempFile)
    try FileDelete(u.path)
    FileMove(tempFile, u.path)
}

UpdateWork(u, uGui, *) {
    try {
        uGui.Destroy()
        ShowToast("Скачивание " u.name "...")
        DownloadWork(u)
        AddLog("Обновлено: " u.name " до v" u.new)
        RebuildLauncher()
        ShowToast(u.name " успешно обновлена!")
    } catch as e {
        AddLog("Ошибка обновления " u.name ": " e.Message)
        ShowToast("Ошибка: " e.Message, true)
    }
}

UpdateLauncher(dlUrl, targetPath, uGui, *) {
    uGui.Destroy()
    tempFile := A_Temp "\launcher_update.ahk"
    ShowToast("Скачивание лаунчера...")
    try {
        DownloadFile(dlUrl, tempFile)
        bat := A_Temp "\upd.bat"
        FileAppend("@echo off`n:wait`ntasklist /FI `"PID eq " DllCall("GetCurrentProcessId") "`" | find /I `"" DllCall("GetCurrentProcessId") "`" >nul`nif not errorlevel 1 (timeout /t 1 >nul & goto wait)`ndel `"" targetPath "`"`nmove `"" tempFile "`" `"" targetPath "`"`nstart `"`" `"" targetPath "`"`ndel `"%~f0`"", bat)
        Run('"' bat '"', , "Hide")
        ExitApp()
    } catch as e {
        ShowDialog("Ошибка загрузки: " e.Message, "Ошибка")
    }
}

; ============================================================
;  Эффекты и трей
; ============================================================
HoverTick() {
    global g_WorkCtrls, CLR_CARD, CLR_CARD_HOV
    static lastHover := -1
    MouseGetPos(, , , &ctrlHwnd, 2)
    newHover := -1
    for i, e in g_WorkCtrls {
        if (e.card.Hwnd = ctrlHwnd || e.iconBox.Hwnd = ctrlHwnd || e.nameTxt.Hwnd = ctrlHwnd || e.descTxt.Hwnd = ctrlHwnd) {
            newHover := i
            break
        }
    }
    if (newHover = lastHover) {
        return
    }
    if (lastHover >= 1) {
        SetCardBg(g_WorkCtrls[lastHover], CLR_CARD)
    }
    if (newHover >= 1) {
        SetCardBg(g_WorkCtrls[newHover], CLR_CARD_HOV)
    }
    lastHover := newHover
}

SetCardBg(e, color) {
    e.card.Opt("Background" color)
    e.nameTxt.Opt("Background" color)
    e.descTxt.Opt("Background" color)
}

CheckGameRunning() {
    global g_GameWasRunning, MyGui
    isRunning := WinExist("ahk_exe GTA5.exe") || WinExist("ahk_exe ragemp_v.exe") || WinExist("ahk_exe RAGE Multiplayer.exe")
    if (isRunning && !g_GameWasRunning) {
        g_GameWasRunning := true
        if DllCall("IsWindowVisible", "Ptr", MyGui.Hwnd) {
            MyGui.Hide()
            AddLog("Игра запущена. Лаунчер скрыт в трей.")
        }
    } else if (!isRunning && g_GameWasRunning) {
        g_GameWasRunning := false
        MyGui.Show()
        AddLog("Игра закрыта. Лаунчер развернут.")
    }
}

UpdateRunningDots() {
    global g_WorkCtrls
    for entry in g_WorkCtrls {
        wTitle := RTrim(Trim(entry.work.window), ".")
        if (wTitle != "") {
            isRunning := WinExist(wTitle)
            entry.iconBox.SetFont("s20 c" (isRunning ? "5EE07C" : "E8B339"), "Segoe UI Emoji")
        }
    }
}

SetupTray() {
    A_IconTip := "NOVA RP — панель работ"
    A_TrayMenu.Delete()
    A_TrayMenu.Add("Показать панель", (*) => (MyGui.Show(), WinActivate("ahk_id " MyGui.Hwnd)))
    A_TrayMenu.Add("Папка works", (*) => Run(WorksDir))
    A_TrayMenu.Add()
    A_TrayMenu.Add("Выход", (*) => ExitApp())
    A_TrayMenu.Default := "Показать панель"
}

OpenWorksFolder() {
    Run(WorksDir)
}

RebuildLauncher() {
    if IsObject(MyGui) {
        isVis := DllCall("IsWindowVisible", "Ptr", MyGui.Hwnd)
        MyGui.Destroy()
    }
    BuildLauncher()
    if isVis = 0 {
        MyGui.Hide()
    }
}

LaunchWork(work, *) {
    if !FileExist(work.path) {
        ShowToast("Файл не найден!", true)
        return
    }
    wTitle := RTrim(Trim(work.window), ".")
    if (wTitle != "" && WinExist(wTitle)) {
        WinActivate(wTitle)
    } else {
        Run('"' A_AhkPath '" "' work.path '"')
        AddLog("Запущено: " work.name)
    }
    IniWrite(A_Now, StateFile, "history", work.name)
}

ShowWorkMenu(work, *) {
    m := Menu()
    m.Add("▶  Запустить", (*) => LaunchWork(work))
    m.Add("📝  Редактировать", (*) => Run('notepad.exe "' work.path '"'))
    m.Add("📂  Папка", (*) => Run('explorer.exe /select,"' work.path '"'))
    m.Add("📌  В избранное", (*) => AddLog("Функция в разработке"))
    m.Add()
    m.Add("❌  Удалить", (*) => (FileDelete(work.path), RebuildLauncher()))
    MouseGetPos(&mx, &my)
    m.Show(mx, my)
}

ScanWorks(dir) {
    results := []
    Loop Files, dir "\*.ahk", "F" {
        try {
            content := FileRead(A_LoopFileFullPath, "UTF-8")
            name := RegExMatch(content, "`am)^\s*;\s*@name\s*:\s*(.+?)\s*$", &m) ? Trim(m[1]) : SubStr(A_LoopFileName, 1, -4)
            icon := RegExMatch(content, "`am)^\s*;\s*@icon\s*:\s*(.+?)\s*$", &m) ? Trim(m[1]) : "📄"
            desc := RegExMatch(content, "`am)^\s*;\s*@desc\s*:\s*(.+?)\s*$", &m) ? Trim(m[1]) : ""
            win  := RegExMatch(content, "`am)^\s*;\s*@window\s*:\s*(.+?)\s*$", &m) ? RTrim(Trim(m[1]), ".") : ""
            ver  := RegExMatch(content, "`am)^\s*;\s*@version\s*:\s*(.+?)\s*$", &m) ? Trim(m[1]) : ""
            url  := RegExMatch(content, "`am)^\s*;\s*@update_url\s*:\s*(.+?)\s*$", &m) ? Trim(m[1]) : ""
            results.Push({name: name, path: A_LoopFileFullPath, window: win, icon: icon, desc: desc, version: ver, update_url: url})
        }
    }
    return results
}

ToggleLog() {
    global g_LogEdit, g_LogVisible
    g_LogVisible := !g_LogVisible
    g_LogEdit.Visible := g_LogVisible
}

WatchWorksFolder() {
    global WorksDir, g_LastWorksCount
    c := 0
    Loop Files, WorksDir "\*.ahk", "F" {
        c++
    }
    if (g_LastWorksCount = 0) {
        g_LastWorksCount := c
        return
    }
    if (c != g_LastWorksCount) {
        g_LastWorksCount := c
        RebuildLauncher()
    }
}

SaveWinPos() {
    global MyGui, StateFile
    try {
        WinGetPos(&wx, &wy, , , "ahk_id " MyGui.Hwnd)
        IniWrite(wx, StateFile, "win", "x")
        IniWrite(wy, StateFile, "win", "y")
    }
    MyGui.Hide()
}
