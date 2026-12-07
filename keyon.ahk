#Requires AutoHotkey v2.0
#SingleInstance Force

#Include lib\configReader.ahk
#Include lib\configValidator.ahk
#Include lib\windowHelper.ahk
#Include lib\appWindowManager.ahk
#Include lib\imeManager.ahk
#Include lib\infoManager.ahk
#Include lib\keyMapManager.ahk
#Include lib\windowControlManager.ahk

SetWorkingDir(A_ScriptDir)
SetTitleMatchMode(2)
SetWinDelay(0)
Persistent(true)

configValidation := configValidator(A_ScriptDir "\config").validate()
isCheckOnly := A_Args.Length && A_Args[1] = "--check"
if configValidation.errors.Length {
  output := "keyon 配置检查失败；脚本未启动。`n"
  for diagnostic in configValidation.errors {
    output .= "- " diagnostic "`n"
  }

  if isCheckOnly {
    FileAppend(output, "*", "UTF-8")
  } else {
    MsgBox(output, "keyon 配置错误", "Iconx")
  }
  ExitApp(1)
}

if isCheckOnly {
  for diagnostic in configValidation.warnings {
    FileAppend("WARN: " diagnostic "`n", "*", "UTF-8")
  }
  FileAppend("PASS: 配置格式、字段、正则和热键检查通过。`n", "*", "UTF-8")
  ExitApp(0)
}

if configValidation.warnings.Length {
  warningText := "部分本地目标不可用，相关规则已安全降级。"
  for index, diagnostic in configValidation.warnings {
    if (index > 4) {
      warningText .= "`n其余提醒可在配置检查中查看。"
      break
    }
    warningText .= "`n" diagnostic
  }
  TrayTip(warningText, "keyon 配置提醒", "Icon!")
}

configPath := A_ScriptDir "\config\apps.ini"
manager := appWindowManager(configPath, configValidation.disabledAppTargets)
imeConfigPath := A_ScriptDir "\config\ime.ini"
inputMethodManager := imeManager(imeConfigPath)
winToolsConfigPath := A_ScriptDir "\config\wintools.ini"
currentInfoManager := infoManager(winToolsConfigPath, inputMethodManager)
keyMapConfigPath := A_ScriptDir "\config\keymap.ini"
currentKeyMapManager := keyMapManager(keyMapConfigPath)
currentWindowControlManager := windowControlManager(winToolsConfigPath)

registeredCount := manager.registerHotkeys()
registeredImeCount := inputMethodManager.registerHotkeys()
registeredInfoCount := currentInfoManager.registerHotkeys()
registeredKeyMapCount := currentKeyMapManager.registerHotkeys()
registeredWindowControlCount := currentWindowControlManager.registerHotkeys()

if (registeredCount = 0 && registeredImeCount = 0 && registeredInfoCount = 0 && registeredKeyMapCount = 0 && registeredWindowControlCount = 0) {
  ; 没有配置有效快捷键时仍保持脚本运行，方便用户编辑配置后手动重载。
  OutputDebug("keyon: 没有启用任何快捷键。")
}
