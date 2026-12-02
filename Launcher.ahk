#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn All
SetTitleMatchMode(2)

; ============================================================
;  АВТО-ЭЛЕВАЦИЯ (Запуск от имени Администратора)
; ============================================================
if !A_IsAdmin {
    try {
        Run('*RunAs "' A_ScriptFullPath '"')
        ExitApp()
    } catch {
        ; Если пользователь отказал в UAC, продолжаем без админа
    }
}

; ============================================================
;  ЗАЩИТА ОТ СИСТЕМНЫХ ПАПОК
; ============================================================
if (A_ScriptDir = A_WinDir "\System32" || A_ScriptDir = A_WinDir "\SysWOW64" || InStr(A_ScriptDir, A_WinDir "\System32\")) {
    MsgBox("Лаунчер запущен из системной папки!`n`nПереместите папку с лаунчером в обычное место (например, C:\GTA_Launcher).", "NOVA RP - Ошибка", "Icon!")
    ExitApp()
}

global LAUNCHER_VERSION := "2.0.2"
global LAUNCHER_UPDATE_URL := "https://raw.githubusercontent.com/Greshnik32/--update/refs/heads/main/updates.txt"

global WorksDir          := A_ScriptDir "\works"
global BackupDir         := WorksDir "\backup"
global LauncherBackupDir := A_ScriptDir "\backup"
global StateFile         := A_ScriptDir "\launcher_state.ini"
global LogFile           := A_ScriptDir "\launcher.log"

if !DirExist(WorksDir)
    DirCreate(WorksDir)
if !DirExist(WorksDir "\lib")
    DirCreate(WorksDir "\lib")
if !DirExist(BackupDir)
    DirCreate(BackupDir)
if !DirExist(LauncherBackupDir)
    DirCreate(LauncherBackupDir)

; Логирование запуска
LogMsg("=== Лаунчер запущен (v" LAUNCHER_VERSION ") ===")
LogMsg("ОС: " A_OSVersion " | Права админа: " (A_IsAdmin ? "Да" : "Нет"))

EnsureCommonLib()
EnsureBgImage()

global MyGui := "", StatusText := "", HeaderStatus := ""
global g_WorkCtrls       := []
global g_WatchingWindow  := ""
global g_PulsePhase      := 0
global g_LastWorksCount  := 0
global g_RebuildPending  := false
global g_UpdateCenterOpen := false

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
global CLR_SOCIAL    := "4A4D57"

SetupTray()
BuildLauncher()

SetTimer(UpdateRunningDots, 1000)
SetTimer(PulseTick, 120)
SetTimer(HoverTick, 60)
SetTimer(WatchWorksFolder, 2000)
SetTimer(() => CheckAllUpdates(true), -4000)

; ============================================================
;  Логирование
; ============================================================
LogMsg(msg) {
    global LogFile
    try {
        FileAppend(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") " | " msg "`n", LogFile, "UTF-8")
    }
}

; ============================================================
;  Красивые скругленные углы (Windows 11)
; ============================================================
MakeWindowRounded(hwnd) {
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 33, "Int*", 2, "UInt", 4)
}

; ============================================================
;  Автозагрузка ресурсов при старте
; ============================================================
EnsureCommonLib() {
    global WorksDir
    commonPath := WorksDir "\lib\Common.ahk"
    if !FileExist(commonPath) {
        url := "https://raw.githubusercontent.com/Greshnik32/--update/refs/heads/main/Common.ahk"
        try DownloadFile(url, commonPath)
    }
}

EnsureBgImage() {
    bgPath    := A_ScriptDir "\bg.png"
    bgNewPath := A_ScriptDir "\bg.png.new"
    bgJpg     := A_ScriptDir "\bg.jpg"

    if FileExist(bgNewPath) {
        try {
            FileDelete(bgPath)
            FileMove(bgNewPath, bgPath)
        }
    }

    if !FileExist(bgPath) && !FileExist(bgJpg) {
        url := "https://raw.githubusercontent.com/Greshnik32/--update/refs/heads/main/bg.png"
        try DownloadFile(url, bgPath)
    }
}

; ============================================================
;  Сетевые хелперы
; ============================================================
FetchUpdate(url) {
    try {
        whr := ComObject("WinHttp.WinHttpRequest.5.1")
        whr.SetTimeouts(3000, 3000, 5000, 5000)
        whr.Open("GET", url, false)
        whr.Send()
        if (whr.Status = 200)
            return whr.ResponseText
    } catch as e {
        LogMsg("Ошибка FetchUpdate: " e.Message)
    }
    return ""
}

DownloadFile(url, destPath) {
    whr := ComObject("WinHttp.WinHttpRequest.5.1")
    whr.SetTimeouts(5000, 5000, 15000, 15000)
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
}

CompareVersions(v1, v2) {
    if (v1 = v2)
        return 0
    p1 := StrSplit(v1, ".")
    p2 := StrSplit(v2, ".")
    maxLen := Max(p1.Length, p2.Length)
    Loop maxLen {
        str1 := (A_Index <= p1.Length) ? RegExReplace(p1[A_Index], "\D", "") : "0"
        str2 := (A_Index <= p2.Length) ? RegExReplace(p2[A_Index], "\D", "") : "0"
        n1 := (str1 = "") ? 0 : Integer(str1)
        n2 := (str2 = "") ? 0 : Integer(str2)
        if (n1 < n2)
            return -1
        if (n1 > n2)
            return 1
    }
    return 0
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
            sections[current] := {version: "", url: "", bgurl: "", log: ""}
            hasSections := true
            continue
        }
        if !hasSections {
            if !sections.Has("Default")
                sections["Default"] := {version: "", url: "", bgurl: "", log: ""}
            current := "Default"
        }
        if (current = "")
            continue
        if RegExMatch(line, "i)^Version=(.+)$", &m)
            sections[current].version := Trim(m[1])
        else if RegExMatch(line, "i)^Url=(.+)$", &m)
            sections[current].url := Trim(m[1])
        else if RegExMatch(line, "i)^BgUrl=(.+)$", &m)
            sections[current].bgurl := Trim(m[1])
        else if RegExMatch(line, "i)^Changelog=(.+)$", &m)
            sections[current].log := Trim(m[1])
    }
    return sections
}

FindSection(sections, allowDefault, keys*) {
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
    if (allowDefault && sections.Has("Default"))
        return sections["Default"]
    return ""
}

; ============================================================
;  Проверка обновлений
; ============================================================
CheckAllUpdates(silent := false) {
    global LAUNCHER_VERSION, LAUNCHER_UPDATE_URL, g_WorkCtrls, g_UpdateCenterOpen, MyGui

    if g_UpdateCenterOpen
        return

    updates := []
    launcherUpd := false
    dbg := []
    needRebuild := false

    lSections := ParseUpdateFile(FetchUpdate(LAUNCHER_UPDATE_URL))
    lSect := FindSection(lSections, true, "Launcher", "Лаунчер", "NOVA RP Лаунчер")
    if IsObject(lSect) {
        dbg.Push(Format("Лаунчер: текущая v{}, найдена v{}", LAUNCHER_VERSION, lSect.version))
        if (lSect.version != "" && lSect.url != "" && CompareVersions(LAUNCHER_VERSION, lSect.version) < 0)
            launcherUpd := {type: "launcher", name: "NOVA RP Лаунчер", old: LAUNCHER_VERSION,
                            new: lSect.version, url: lSect.url, bgurl: lSect.bgurl, log: lSect.log}
    }

    for entry in g_WorkCtrls {
        work := entry.work
        if !(work.HasProp("update_url") && work.update_url != "" && work.HasProp("version") && work.version != "")
            continue

        wSections := ParseUpdateFile(FetchUpdate(work.update_url))
        SplitPath(work.path, , , , &basename)
        wSect := FindSection(wSections, false, basename, work.name)

        if IsObject(wSect) {
            dbg.Push(Format("{}: текущая v{}, найдена v{}", work.name, work.version, wSect.version))
            if (wSect.version != "" && wSect.url != "" && CompareVersions(work.version, wSect.version) < 0) {
                updates.Push({type: "work", name: work.name, old: work.version, new: wSect.version,
                              url: wSect.url, log: wSect.log, path: work.path, icon: work.icon})
                
                ; Помечаем карточку, что есть обновление
                if !(work.HasProp("hasUpdate") && work.hasUpdate) {
                    work.hasUpdate := true
                    needRebuild := true
                }
            } else {
                if (work.HasProp("hasUpdate") && work.hasUpdate) {
                    work.hasUpdate := false
                    needRebuild := true
                }
            }
        }
    }

    if needRebuild
        RebuildLauncher()

    if (launcherUpd || updates.Length > 0) {
        g_UpdateCenterOpen := true
        ShowUpdatesCenter(launcherUpd, updates)
    } else if (!silent) {
        msg := "Обновлений нет.`n`nДиагностика:`n"
        for v in dbg
            msg .= v "`n"
        MsgBox(msg, "Проверка обновлений", "Iconi Owner" MyGui.Hwnd)
    }
}

ShowUpdatesCenter(launcherUpd, updates) {
    global CLR_BG, CLR_CARD, CLR_GOLD, CLR_TEXT, CLR_TEXT_DIM, CLR_GREEN, g_UpdateCenterOpen

    uGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "Центр обновлений")
    uGui.BackColor := CLR_BG
    uGui.MarginX := 15
    uGui.MarginY := 15
    uGui.SetFont("s10", "Segoe UI")
    uGui.Add("Text", Format("x-15 y-15 w550 h3 Background{}", CLR_GOLD), "")

    t1 := uGui.Add("Text", Format("x15 y15 w500 h30 Background{} c{}", CLR_BG, CLR_GOLD), "🚀 Доступны обновления!")
    t1.SetFont("s14 Bold")

    y := 60
    cardH   := 120
    cardGap := 10

    if IsObject(launcherUpd) {
        uGui.Add("Text", Format("x15 y{} w520 h{} Background{}", y, cardH, CLR_CARD), "")
        nameTxt := uGui.Add("Text", Format("x30 y{} w480 h22 Background{} c{}", y+10, CLR_CARD, CLR_TEXT), launcherUpd.name)
        nameTxt.SetFont("s10 Bold")
        uGui.Add("Text", Format("x30 y{} w480 h18 Background{} c{}", y+35, CLR_CARD, CLR_GREEN), "v" launcherUpd.old "  →  v" launcherUpd.new)
        if (launcherUpd.log != "") {
            logTxt := uGui.Add("Text", Format("x30 y{} w480 h60 Background{} c{} +Wrap", y+57, CLR_CARD, CLR_TEXT_DIM), "📝 " launcherUpd.log)
            logTxt.SetFont("s9")
        }
        btn := uGui.Add("Text", Format("x460 y{} w60 h24 +0x200 +0x100 Center Background{} c{}", y+10, CLR_BG, CLR_GOLD), "Обновить")
        btn.OnEvent("Click", (*) => UpdateLauncher(launcherUpd.url, A_ScriptFullPath, uGui, launcherUpd.bgurl))
        y += cardH + cardGap
    }

    for u in updates {
        uGui.Add("Text", Format("x15 y{} w520 h{} Background{}", y, cardH, CLR_CARD), "")
        nameTxt := uGui.Add("Text", Format("x30 y{} w480 h22 Background{} c{}", y+10, CLR_CARD, CLR_TEXT), u.icon " " u.name)
        nameTxt.SetFont("s10 Bold")
        uGui.Add("Text", Format("x30 y{} w480 h18 Background{} c{}", y+35, CLR_CARD, CLR_GREEN), "v" u.old "  →  v" u.new)
        if (u.log != "") {
            logTxt := uGui.Add("Text", Format("x30 y{} w480 h60 Background{} c{} +Wrap", y+57, CLR_CARD, CLR_TEXT_DIM), "📝 " u.log)
            logTxt.SetFont("s9")
        }
        btn := uGui.Add("Text", Format("x460 y{} w60 h24 +0x200 +0x100 Center Background{} c{}", y+10, CLR_BG, CLR_GOLD), "Обновить")
        btn.OnEvent("Click", UpdateWork.Bind(u, uGui))
        y += cardH + cardGap
    }

    y += 10
    if (updates.Length > 0) {
        btnAll := uGui.Add("Text", Format("x15 y{} w250 h40 +0x200 +0x100 Center Background{} c{}", y, CLR_GOLD, CLR_BG), "Обновить все работы")
        btnAll.SetFont("s10 Bold")
        btnAll.OnEvent("Click", UpdateAllWorks.Bind(updates, uGui))
    }

    closeHandler(*) {
        global g_UpdateCenterOpen
        g_UpdateCenterOpen := false
        try uGui.Destroy()
    }

    btnClose := uGui.Add("Text", Format("x285 y{} w250 h40 +0x200 +0x100 Center Background{} c{}", y, CLR_CARD, CLR_TEXT), "Закрыть")
    btnClose.OnEvent("Click", closeHandler)

    uGui.OnEvent("Close", closeHandler)
    uGui.Show(Format("w550 h{} Center", y + 60))
    
    MakeWindowRounded(uGui.Hwnd)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", uGui.Hwnd, "UInt", 20, "Int*", 1, "UInt", 4)
}

DownloadWork(u) {
    global BackupDir
    SplitPath(u.path, , , &ext, &name_no_ext)
    tempFile := A_Temp "\" name_no_ext "_update." ext

    if FileExist(u.path) && DirExist(BackupDir) {
        bakName := name_no_ext "_" FormatTime(A_Now, "yyyyMMdd_HHmmss") "." ext
        try FileCopy(u.path, BackupDir "\" bakName)
        backups := []
        Loop Files, BackupDir "\" name_no_ext "_*." ext, "F"
            backups.Push(A_LoopFilePath)
        if (backups.Length > 5) {
            Sort(backups)
            Loop backups.Length - 5
                try FileDelete(backups[A_Index])
        }
    }

    DownloadFile(u.url, tempFile)
    try FileDelete(u.path)
    FileMove(tempFile, u.path)
    LogMsg("Обновлена работа: " u.name " -> v" u.new)
}

UpdateWork(u, uGui, *) {
    global g_UpdateCenterOpen
    try {
        DownloadWork(u)
        g_UpdateCenterOpen := false
        MsgBox(u.name " успешно обновлена до v" u.new "!", "Успех", "Iconi Owner" uGui.Hwnd)
        uGui.Destroy()
        RebuildLauncher()
    } catch as e {
        LogMsg("Ошибка обновления " u.name ": " e.Message)
        MsgBox("Ошибка обновления " u.name ":`n" e.Message, "Ошибка", "Iconx Owner" uGui.Hwnd)
    }
}

UpdateAllWorks(updates, uGui, *) {
    global g_UpdateCenterOpen
    ok := 0, fail := 0, failList := ""
    for u in updates {
        try {
            DownloadWork(u)
            ok++
        } catch as e {
            fail++
            failList .= "• " u.name ": " e.Message "`n"
            LogMsg("Ошибка обновления " u.name ": " e.Message)
        }
    }
    if (fail = 0)
        MsgBox("Все " ok " работ успешно обновлены!", "Успех", "Iconi Owner" uGui.Hwnd)
    else
        MsgBox(ok " обновлено, " fail " с ошибкой:`n`n" failList, "Внимание", "Icon! Owner" uGui.Hwnd)
    g_UpdateCenterOpen := false
    uGui.Destroy()
    RebuildLauncher()
}

UpdateLauncher(dlUrl, targetPath, uGui, bgUrl := "", *) {
    global CLR_BG, CLR_GOLD, LauncherBackupDir, g_UpdateCenterOpen

    g_UpdateCenterOpen := false
    uGui.Destroy()
    SplitPath(targetPath, , , &ext, &name_no_ext)
    tempFile := A_Temp "\" name_no_ext "_update." ext

    bgPath    := A_ScriptDir "\bg.png"
    bgNewPath := A_ScriptDir "\bg.png.new"
    hasBgUpdate := false

    pGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "Загрузка лаунчера...")
    pGui.BackColor := CLR_BG
    pGui.SetFont("s10", "Segoe UI")
    pGui.Add("Text", Format("x15 y15 w300 c{} Background{}", CLR_GOLD, CLR_BG), "Скачивание обновления лаунчера...")
    pBar := pGui.Add("Progress", Format("x15 y45 w300 h20 Background{} c{}", CLR_BG, CLR_GOLD), 0)
    pGui.Show("w330 h80 Center")
    MakeWindowRounded(pGui.Hwnd)

    try {
        DownloadFile(dlUrl, tempFile)
        pBar.Value := 50
    } catch as e {
        LogMsg("Ошибка загрузки Лаунчера: " e.Message)
        MsgBox("Ошибка загрузки лаунчера:`n" e.Message, "Ошибка", "Iconx Owner" pGui.Hwnd)
        pGui.Destroy()
        return
    }

    if (bgUrl != "") {
        try FileDelete(bgNewPath)
        Loop 2 {
            try {
                DownloadFile(bgUrl, bgNewPath)
                hasBgUpdate := true
                break
            } catch {
                Sleep(500)
            }
        }
    }
    pBar.Value := 100
    pGui.Destroy()

    if FileExist(targetPath) && DirExist(LauncherBackupDir) {
        bakName := "Launcher_" FormatTime(A_Now, "yyyyMMdd_HHmmss") "." ext ".bak"
        try FileCopy(targetPath, LauncherBackupDir "\" bakName)
        backups := []
        Loop Files, LauncherBackupDir "\Launcher_*." ext ".bak", "F"
            backups.Push(A_LoopFilePath)
        if (backups.Length > 3) {
            Sort(backups)
            Loop backups.Length - 3
                try FileDelete(backups[A_Index])
        }
    }

    updater := A_Temp "\nova_updater.ahk"
    q := Chr(34)

    updCode := "#Requires AutoHotkey v2.0`n"
        . "#SingleInstance Force`n"
        . "Sleep(1500)`n"
        . "Loop 10 {`n"
        . "    if !FileExist(" q targetPath q ")`n"
        . "        break`n"
        . "    try FileDelete(" q targetPath q ")`n"
        . "    Sleep(300)`n"
        . "}`n"
        . "FileMove(" q tempFile q ", " q targetPath q ")`n"

    if hasBgUpdate {
        updCode .= "if FileExist(" q bgNewPath q ") {`n"
            . "    Loop 10 {`n"
            . "        if !FileExist(" q bgPath q ")`n"
            . "            break`n"
            . "        try FileDelete(" q bgPath q ")`n"
            . "        Sleep(300)`n"
            . "    }`n"
            . "    try FileMove(" q bgNewPath q ", " q bgPath q ")`n"
            . "}`n"
    }

    updCode .= "Run(" q targetPath q ")`n"
        . "FileDelete(A_ScriptFullPath)`n"
        . "ExitApp()`n"

    try FileDelete(updater)
    FileAppend(updCode, updater, "UTF-8")

    LogMsg("Запуск скрипта обновления лаунчера.")
    Run(q A_AhkPath q " " q updater q, , "Hide")
    ExitApp()
}

; ============================================================
;  Построение лаунчера (Расширенный UI 950px)
; ============================================================
BuildLauncher() {
    global WorksDir, MyGui, StatusText, HeaderStatus, g_WorkCtrls, LAUNCHER_VERSION
    global CLR_BG, CLR_CARD, CLR_CARD_HOV, CLR_GOLD, CLR_GOLD_DIM
    global CLR_TEXT, CLR_TEXT_DIM, CLR_ICON_BG, CLR_GREEN, StateFile, CLR_SOCIAL

    if IsObject(MyGui) {
        try MyGui.Destroy()
    }
    g_WorkCtrls := []

    MyGui := Gui("+AlwaysOnTop -Resize -MaximizeBox", "NOVA RP — Панель работ")
    MyGui.BackColor := CLR_BG
    MyGui.MarginX := 0
    MyGui.MarginY := 0

    ; Расширенный фон (950x700)
    if FileExist(A_ScriptDir "\bg.png")
        MyGui.Add("Picture", "x0 y0 w950 h700", A_ScriptDir "\bg.png")
    else if FileExist(A_ScriptDir "\bg.jpg")
        MyGui.Add("Picture", "x0 y0 w950 h700", A_ScriptDir "\bg.jpg")

    MyGui.Add("Text", "x0 y0 w950 h3 Background" CLR_GOLD, "")

    ; Шапка
    logoPath := A_ScriptDir "\logo.png"
    if FileExist(logoPath) {
        MyGui.Add("Picture", "x25 y15 w48 h48 BackgroundTrans", logoPath)
    } else {
        ph := MyGui.Add("Text", "x25 y15 w48 h48 +0x200 Center Background" CLR_ICON_BG, "N")
        ph.SetFont("s24 Bold Italic c" CLR_GOLD, "Segoe UI")
    }

    novaTxt := MyGui.Add("Text", "x80 y15 w110 h32 BackgroundTrans", "NOVA")
    novaTxt.SetFont("s24 Bold Italic c" CLR_GOLD, "Arial Black")

    rpTxt := MyGui.Add("Text", "x190 y20 w60 h24 BackgroundTrans", "RP")
    rpTxt.SetFont("s16 Bold c" CLR_TEXT, "Segoe UI")

    subTxt := MyGui.Add("Text", "x83 y48 w400 h16 BackgroundTrans", "ПАНЕЛЬ УПРАВЛЕНИЯ РАБОТАМИ")
    subTxt.SetFont("s8 Bold c" CLR_GOLD_DIM, "Segoe UI")

    HeaderStatus := MyGui.Add("Text", "x630 y26 w140 h18 BackgroundTrans", "●  СИСТЕМА ГОТОВА")
    HeaderStatus.SetFont("s8 Bold c" CLR_GREEN, "Segoe UI")

    updBtn := MyGui.Add("Text", Format("x780 y22 w70 h22 +0x200 Center Background{} c{}", CLR_CARD, CLR_GOLD_DIM), "🔄 Обн.")
    updBtn.SetFont("s8 Bold", "Segoe UI")
    updBtn.OnEvent("Click", (*) => CheckAllUpdates(false))

    verTxt := MyGui.Add("Text", Format("x860 y22 w70 h22 +0x200 Center Background{}", CLR_CARD), "v" LAUNCHER_VERSION)
    verTxt.SetFont("s9 Bold c" CLR_GOLD_DIM, "Segoe UI")

    MyGui.Add("Text", "x0 y75 w950 h1 Background" CLR_GOLD, "")

    ; Список работ (слева, ширина 570)
    works := ScanWorks(WorksDir)
    y := 95

    if (works.Length = 0) {
        t1 := MyGui.Add("Text", Format("x30 y{} w560 h22 BackgroundTrans", y), "Нет работ")
        t1.SetFont("s11 Bold c" CLR_TEXT, "Segoe UI")

        t2 := MyGui.Add("Text", Format("x30 y{} w560 h22 BackgroundTrans", y + 30), WorksDir)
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

            ; ✅ Кнопка обновления на карточке
            if (work.HasProp("hasUpdate") && work.hasUpdate) {
                uBtn := MyGui.Add("Text", Format("x490 y{} w60 h24 +0x200 +0x100 Center Background{} c{}", y + 22, CLR_GREEN, CLR_BG), "⬇️ Обн.")
                uBtn.SetFont("s8 Bold", "Segoe UI")
                uBtn.OnEvent("Click", (*) => CheckAllUpdates(false))
                ; Можно добавить uBtn в g_WorkCtrls для изменения цвета при наведении, если нужно.
            }

            g_WorkCtrls.Push({
                work: work, card: card, iconBox: iconBox, nameTxt: nameTxt,
                descTxt: descTxt, dotTxt: dotTxt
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

    ; Правая колонка (Соц сети)
    socY := 95
    socTitle := MyGui.Add("Text", "x630 y" socY " w250 h22 BackgroundTrans", "НАШИ СЕТИ")
    socTitle.SetFont("s9 Bold c" CLR_GOLD_DIM, "Segoe UI")
    socY += 30

    ; Кнопки соцсетей (Заглушки)
    socials := [
        {name: "Discord",  color: "5865F2", url: "https://discord.gg/yourlink"},
        {name: "Telegram", color: "26A5E4", url: "https://t.me/yourlink"},
        {name: "YouTube",  color: "FF0000", url: "https://youtube.com/@yourlink"}
    ]

    for soc in socials {
        sBtn := MyGui.Add("Text", Format("x630 y{} w250 h36 +0x200 +0x100 Center Background{} c{}", socY, soc.color, CLR_TEXT), soc.name)
        sBtn.SetFont("s10 Bold", "Segoe UI")
        sBtn.OnEvent("Click", RunLink.Bind(soc.url))
        socY += 45
    }

    ; Статус и путь снизу
    StatusText := MyGui.Add("Text", Format("x30 y{} w560 h18 BackgroundTrans", y + 48), "Готов · Найдено работ: " works.Length)
    StatusText.SetFont("s9 c" CLR_TEXT_DIM, "Segoe UI")

    pathTxt := MyGui.Add("Text", Format("x30 y{} w560 h16 BackgroundTrans", y + 72), "📁  " WorksDir)
    pathTxt.SetFont("s8 c" CLR_TEXT_DIM, "Segoe UI")

    MyGui.Add("Text", Format("x0 y{} w950 h3 Background{}", y + 96, CLR_GOLD), "")

    MyGui.OnEvent("Close", (*) => SaveWinPos())
    MyGui.OnEvent("Escape", (*) => MyGui.Hide())

    sx := IniRead(StateFile, "win", "x", "")
    sy := IniRead(StateFile, "win", "y", "")
    posOpt := (sx != "" && sy != "") ? "x" sx " y" sy : "Center"

    MyGui.Show(Format("w950 h{} {}", y + 120, posOpt))

    MakeWindowRounded(MyGui.Hwnd)
    try DllCall("Shell32\DragAcceptFiles", "Ptr", MyGui.Hwnd, "Int", 1)
    UpdateRunningDots()
}

; ✅ ВОССТАНОВЛЕННАЯ ФУНКЦИЯ
SetHeaderStatus(text, color := "") {
    global HeaderStatus, CLR_GREEN
    if !IsObject(HeaderStatus)
        return
    HeaderStatus.Value := text
    HeaderStatus.SetFont("s8 Bold c" (color != "" ? color : CLR_GREEN), "Segoe UI")
}

RunLink(url, *) {
    Run(url)
}

; ============================================================
;  Кастомный курсор (WM_SETCURSOR)
; ============================================================
OnMessage(0x0020, WM_SETCURSOR)
WM_SETCURSOR(wParam, lParam, msg, hwnd) {
    global g_WorkCtrls, MyGui
    ; Проверяем, находится ли курсор над нашими кликабельными элементами
    ctrlHwnd := wParam
    isHand := false
    
    ; Проверяем карточки работ
    for e in g_WorkCtrls {
        if (ctrlHwnd = e.card.Hwnd || ctrlHwnd = e.iconBox.Hwnd || ctrlHwnd = e.nameTxt.Hwnd || ctrlHwnd = e.descTxt.Hwnd || ctrlHwnd = e.dotTxt.Hwnd) {
            isHand := true
            break
        }
    }
    
    if (isHand) {
        ; 32649 = IDC_HAND (рука)
        DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", 32649, "Ptr"))
        return 1
    }
    return
}

; ============================================================
;  Эффекты (Hover)
; ============================================================
HoverTick(*) {
    global g_WorkCtrls, CLR_CARD, CLR_CARD_HOV, CLR_GOLD, CLR_ICON_BG, CLR_TEXT
    static lastHover := -1
    MouseGetPos(, , , &ctrlHwnd, 1)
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

    if (lastHover >= 1 && lastHover <= g_WorkCtrls.Length) {
        SetCardBg(g_WorkCtrls[lastHover], CLR_CARD, CLR_ICON_BG, CLR_TEXT)
    }

    if (newHover >= 1) {
        SetCardBg(g_WorkCtrls[newHover], CLR_CARD_HOV, "3A2E14", CLR_GOLD) ; Подсветка иконки
    }

    lastHover := newHover
}

SetCardBg(e, color, iconColor, textColor) {
    e.card.Opt("Background" color)
    e.nameTxt.Opt("Background" color)
    e.descTxt.Opt("Background" color)
    e.dotTxt.Opt("Background" color)
    e.iconBox.Opt("Background" iconColor)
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
    global WorksDir, g_LastWorksCount, g_RebuildPending
    c := 0
    Loop Files, WorksDir "\*.ahk", "F"
        c++
    if (g_LastWorksCount = 0) {
        g_LastWorksCount := c
        return
    }
    if (c != g_LastWorksCount) {
        g_LastWorksCount := c
        if !g_RebuildPending {
            g_RebuildPending := true
            SetTimer(() => (g_RebuildPending := false, RebuildLauncher()), -500)
        }
    }
}

; ============================================================
;  Трей, Drag&Drop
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
;  Сканирование
; ============================================================
ScanWorks(dir) {
    results := []
    Loop Files, dir "\*.ahk", "F" {
        fullPath := A_LoopFileFullPath
        name := SubStr(A_LoopFileName, 1, -4)
        window := "", icon := "", desc := "", version := "", update_url := ""
        try {
            content := FileRead(fullPath, "UTF-8")
            if RegExMatch(content, "`ami)^\s*;\s*@icon\s*:\s*(.+?)\s*$", &m)
                icon := Trim(m[1])
            if RegExMatch(content, "`ami)^\s*;\s*@name\s*:\s*(.+?)\s*$", &m) {
                rawName := Trim(m[1])
                if (icon = "" && RegExMatch(rawName, "^([\p{So}\p{Sk}]+)\s*(.+)$", &em)) {
                    icon := em[1], name := Trim(em[2])
                } else name := rawName
            }
            if RegExMatch(content, "`ami)^\s*;\s*@window\s*:\s*(.+?)\s*$", &m)
                window := RTrim(Trim(m[1]), ".")
            if RegExMatch(content, "`ami)^\s*;\s*@desc\s*:\s*(.+?)\s*$", &m)
                desc := Trim(m[1])
            if RegExMatch(content, "`ami)^\s*;\s*@version\s*:\s*(.+?)\s*$", &m)
                version := Trim(m[1])
            if RegExMatch(content, "`ami)^\s*;\s*@update_url\s*:\s*(.+?)\s*$", &m)
                update_url := Trim(m[1])
        }
        if (icon = "")
            icon := "📄"
        results.Push({name: name, path: fullPath, window: window, icon: icon, desc: desc, version: version, update_url: update_url})
    }
    return results
}

ShowWorkMenu(work, *) {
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
    global MyGui
    if (MsgBox("Удалить файл «" work.name "»?", "Подтверждение", "YesNo Icon? Owner" MyGui.Hwnd) = "Yes")
        try FileDelete(work.path)
    RebuildLauncher()
}

; ============================================================
;  Запуск / скрытие / отслеживание
; ============================================================
LaunchWork(work, *) {
    global StatusText, g_WatchingWindow, StateFile, CLR_GOLD, CLR_RED

    if !IsObject(StatusText)
        return

    StatusText.Value := "⏳  Запуск: " work.name " ..."
    SetHeaderStatus("⏳  ЗАПУСК...", CLR_GOLD)
    wTitle := RTrim(Trim(work.window), ".")

    if !FileExist(work.path) {
        StatusText.Value := "✕  Файл не найден: " work.path
        SetHeaderStatus("✕  ОШИБКА", CLR_RED)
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
            SetHeaderStatus("✕  ОШИБКА", CLR_RED)
            LogMsg("Ошибка запуска " work.name ": " e.Message)
            return
        }
    }

    StatusText.Value := "▶  Запущено: " work.name
    IniWrite(A_Now, StateFile, "history", work.name)
    LogMsg("Запущена работа: " work.name)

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
        SetHeaderStatus("▶  РАБОТАЕТ")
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
    global MyGui, StatusText, g_WatchingWindow, CLR_GREEN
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
        SetHeaderStatus("●  СИСТЕМА ГОТОВА", CLR_GREEN)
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
