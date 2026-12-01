; ============================================================
;  NOVA RP — Общие функции для ботов
;  Подключается через #Include lib\Common.ahk
; ============================================================
#Requires AutoHotkey v2.0

; Активация окна игры — единый список для всех ботов
TryActivateGame() {
    for exe in ["ahk_exe GTA5.exe", "ahk_exe ragemp_v.exe", "ahk_exe RAGE Multiplayer.exe",
                "ahk_exe RAGEMP.exe", "ahk_exe GTA5_Enhanced.exe", "ahk_exe FiveM.exe"] {
        if WinExist(exe) {
            try {
                WinActivate(exe)
                if WinWaitActive(exe, "", 1.5)
                    return true
            }
        }
    }
    for title in ["Grand Theft Auto V", "Grand Theft Auto V Enhanced", "RAGE Multiplayer", "FiveM"] {
        if WinExist(title) {
            try {
                WinActivate(title)
                if WinWaitActive(title, "", 1.5)
                    return true
            }
        }
    }
    return false
}

; Тёмная тема для контролов
DarkMode(ctrl) {
    try DllCall("uxtheme\SetWindowTheme", "Ptr", ctrl.Hwnd, "Str", "DarkMode_Explorer", "Ptr", 0)
}