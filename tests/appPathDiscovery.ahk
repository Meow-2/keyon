#Requires AutoHotkey v2.0
#Include ..\lib\configReader.ahk
#Include ..\lib\appWindowManager.ahk

testRoot := A_Temp "\keyon-path-discovery-" A_TickCount
testError := ""
try {
  olderExe := testRoot "\JetBrains\DataGrip 2026.2.2\bin\datagrip64.exe"
  newerExe := testRoot "\JetBrains\DataGrip 2026.10.0\bin\datagrip64.exe"
  DirCreate(testRoot "\JetBrains\DataGrip 2026.2.2\bin")
  DirCreate(testRoot "\JetBrains\DataGrip 2026.10.0\bin")
  FileAppend("stub", olderExe)
  FileAppend("stub", newerExe)

  manager := appWindowManager(testRoot "\missing-apps.ini")
  resolved := manager.resolveConfiguredTarget(testRoot "\JetBrains\DataGrip*\bin\datagrip64.exe")
  if (StrLower(resolved) != StrLower(newerExe)) {
    throw Error("Expected the numerically highest version; got " resolved)
  }

  missingWasReported := false
  try {
    manager.resolveConfiguredTarget(testRoot "\MissingApp*\bin\app.exe")
  } catch Error {
    missingWasReported := true
  }
  if !missingWasReported {
    throw Error("A wildcard path with no matching executable must report an error.")
  }

  unresolvedVariableWasReported := false
  try {
    manager.resolveConfiguredTarget("%KEYON_QUALITY7_UNSET%\app.exe")
  } catch Error as err {
    unresolvedVariableWasReported := InStr(err.Message, "KEYON_QUALITY7_UNSET") > 0
  }
  if !unresolvedVariableWasReported {
    throw Error("An unresolved environment variable must name itself in the error.")
  }

} catch Error as err {
  testError := err.Message
} finally {
  if DirExist(testRoot) {
    DirDelete(testRoot, true)
  }
}

if (testError != "") {
  FileAppend("FAIL: " testError "`n", "*")
  ExitApp(1)
}

FileAppend("PASS: wildcard discovery selects the highest numeric version and reports missing matches.`n", "*")
ExitApp(0)
