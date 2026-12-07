#Requires AutoHotkey v2.0
#Include ..\lib\configValidator.ahk

configDir := A_Args.Length ? A_Args[1] : A_ScriptDir "\..\config"
validation := configValidator(configDir).validate()

if validation.errors.Length {
  FileAppend("keyon 配置检查失败。`n", "*", "UTF-8")
  for diagnostic in validation.errors {
    FileAppend("- " diagnostic "`n", "*", "UTF-8")
  }
  ExitApp(1)
}

for diagnostic in validation.warnings {
  FileAppend("WARN: " diagnostic "`n", "*", "UTF-8")
}
FileAppend("PASS: 配置格式、字段、正则和热键检查通过。`n", "*", "UTF-8")
ExitApp(0)
