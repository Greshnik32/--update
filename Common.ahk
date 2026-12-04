; ============================================================
;  NOVA RP — Общие функции для ботов
;  Подключается через: #Include lib\Common.ahk
;  ⚠ Функции из этого файла НЕ должны дублироваться в ботах
; ============================================================
#Requires AutoHotkey v2.0

global CLR_BG        := "101216"
global CLR_CARD      := "1A1D23"
global CLR_CARD_HOV  := "262A32"
global CLR_GOLD      := "E8B339"
global CLR_GOLD_DIM  := "8C6B1E"
global CLR_GREEN     := "5EE07C"
global CLR_RED       := "E06060"
global CLR_TEXT      := "E8E8EC"
global CLR_TEXT_DIM  := "7A7A85"
global CLR_ICON_BG   := "2E2410"

TryActivateGame() {
    for exe in ["ahk_exe GTA5.exe", "ahk_exe ragemp_v.exe", "ahk_exe RAGE Multiplayer.exe",
                "ahk_exe RAGEMP.exe", "ahk_exe GTA5_Enhanced.exe", "ahk_exe FiveM.exe",
                "ahk_exe FiveM_b2944_GTAProcess.exe"] {
        if WinExist(exe) {
            if WinActive(exe)
                return true
            try {
                WinActivate(exe)
                if WinWaitActive(exe, "", 1.5)
                    return true
            }
        }
    }
    for title in ["Grand Theft Auto V", "Grand Theft Auto V Enhanced", "RAGE Multiplayer", "FiveM"] {
        if WinExist(title) {
            if WinActive(title)
                return true
            try {
                WinActivate(title)
                if WinWaitActive(title, "", 1.5)
                    return true
            }
        }
    }
    return false
}

IsGameActive() {
    for exe in ["ahk_exe GTA5.exe", "ahk_exe ragemp_v.exe", "ahk_exe RAGE Multiplayer.exe",
                "ahk_exe RAGEMP.exe", "ahk_exe GTA5_Enhanced.exe", "ahk_exe FiveM.exe",
                "ahk_exe FiveM_b2944_GTAProcess.exe"] {
        if WinActive(exe)
            return true
    }
    for title in ["Grand Theft Auto V", "Grand Theft Auto V Enhanced", "RAGE Multiplayer", "FiveM"] {
        if WinActive(title)
            return true
    }
    return false
}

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

SleepChunks(ms) {
    global running
    end := A_TickCount + ms
    while (running && A_TickCount < end) {
        remaining := end - A_TickCount
        Sleep(Min(remaining, 50))
    }
}

DarkMode(ctrl) {
    try DllCall("uxtheme\SetWindowTheme", "Ptr", ctrl.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)
}

SetAcrylic(hwnd) {
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 38, "Int*", 2, "UInt", 4)
    try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 20, "Int*", 1, "UInt", 4)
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

DrawBannerBitmap(w, h, colorFrom, colorTo, accentColor) {
    static ready := false, pToken := 0
    if !ready {
        si := Buffer(24, 0)
        NumPut("UInt", 1, si, 0)
        if (DllCall("gdiplus\GdiplusStartup", "UPtr*", &pToken, "Ptr", si, "Ptr", 0) != 0)
            return 0
        ready := true
    }

    pBitmap := 0
    if (DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", w, "Int", h, "Int", 0, "Int", 0x22009, "Ptr", 0, "Ptr*", &pBitmap) != 0 || !pBitmap)
        return 0

    pGfx := 0
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pBitmap, "Ptr*", &pGfx)
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", pGfx, "Int", 4)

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

    cAcc := 0xFF000000 | Integer("0x" accentColor)
    pAcc := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", cAcc, "Float", 2.0, "Int", 2, "Ptr*", &pAcc)
    if pAcc {
        DllCall("gdiplus\GdipDrawLineI", "Ptr", pGfx, "Ptr", pAcc, "Int", 0, "Int", h - 2, "Int", w, "Int", h - 2)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pAcc)
    }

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
