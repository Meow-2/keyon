; 校验四个 INI 配置文件，避免读取器把错误值悄悄转换成默认行为。
class configValidator {
  __New(configDir) {
    this.configDir := configDir
    this.baseDir := RegExReplace(RTrim(configDir, "\/"), "[\\/][^\\/]+$", "")
    this.errors := []
    this.warnings := []
    this.disabledAppTargets := Map()
    this.activeHotkeys := []
    this.imeModuleEnabled := true
  }

  ; 返回自身，供启动入口根据 errors 和 warnings 决定阻止启动或安全降级。
  validate() {
    this.validateFile("apps.ini", "apps")
    this.validateFile("ime.ini", "ime")
    this.validateFile("wintools.ini", "wintools")
    this.validateFile("keymap.ini", "keymap")
    this.validateHotkeyConflicts()
    return this
  }

  validateFile(fileName, fileKind) {
    filePath := this.configDir "\" fileName
    if !FileExist(filePath) {
      this.warnings.Push("config\" fileName ": 文件不存在，该配置类别将以空配置安全运行。")
      return
    }

    try {
      fileText := FileRead(filePath, "UTF-8")
    } catch Error {
      this.addError(fileName, "", "", 0, "无法读取配置文件。", "检查文件编码和读取权限。")
      return
    }

    sections := this.parseIni(fileName, fileText)
    if (fileKind = "ime" && sections.Has("general")) {
      this.imeModuleEnabled := this.readBoolValue(sections["general"], "enabled", true)
    }
    for sectionKey, section in sections {
      switch fileKind {
        case "apps":
          this.validateAppSection(fileName, section)
        case "ime":
          this.validateImeSection(fileName, section)
        case "wintools":
          this.validateWinToolsSection(fileName, section)
        case "keymap":
          this.validateKeyMapSection(fileName, section)
      }
    }
  }

  ; 只接受标准的 [section] 与 key=value 行；注释和空行不参与解析。
  parseIni(fileName, fileText) {
    sections := Map()
    currentSection := ""

    for lineNumber, rawLine in StrSplit(fileText, "`n", "`r") {
      line := Trim(rawLine)
      if (line = "" || SubStr(line, 1, 1) = ";") {
        continue
      }

      if (SubStr(line, 1, 1) = "[") {
        if !RegExMatch(line, "^\[([^\]]+)\]$", &match) {
          this.addError(fileName, "", "", lineNumber, "section 标题格式无效。", "使用非空的 [sectionName]，并移除标题后的额外字符。")
          currentSection := ""
          continue
        }

        sectionName := Trim(match[1])
        if (sectionName = "") {
          this.addError(fileName, "", "", lineNumber, "section 名称不能为空。", "为配置块填写名称。")
          currentSection := ""
          continue
        }

        sectionKey := StrLower(sectionName)
        if sections.Has(sectionKey) {
          section := sections[sectionKey]
          this.addError(fileName, sectionName, "", lineNumber, "section 重复出现。", "合并同名配置块，避免读取结果不明确。")
        } else {
          section := { name: sectionName, line: lineNumber, keys: Map() }
          sections[sectionKey] := section
        }
        currentSection := section
        continue
      }

      equalsAt := InStr(line, "=")
      if !equalsAt {
        this.addError(fileName, currentSection ? currentSection.name : "", "", lineNumber, "配置行不是 key=value 格式。", "填写字段和值，或在整行前加分号将其注释。")
        continue
      }

      keyName := Trim(SubStr(line, 1, equalsAt - 1))
      if (keyName = "") {
        this.addError(fileName, currentSection ? currentSection.name : "", "", lineNumber, "字段名不能为空。", "在等号左侧填写已支持的字段名。")
        continue
      }

      if !IsObject(currentSection) {
        this.addError(fileName, "", keyName, lineNumber, "字段必须位于 section 内。", "先添加 [sectionName] 标题。")
        continue
      }

      keyKey := StrLower(keyName)
      if currentSection.keys.Has(keyKey) {
        firstLine := currentSection.keys[keyKey].line
        this.addError(fileName, currentSection.name, keyName, lineNumber, "字段重复出现（首次在第 " firstLine " 行）。", "保留一个字段定义，避免配置值不明确。")
        continue
      }

      currentSection.keys[keyKey] := { name: keyName, value: Trim(SubStr(line, equalsAt + 1)), line: lineNumber }
    }

    return sections
  }

  validateAppSection(fileName, section) {
    rules := Map(
      "enabled", this.rule("bool", "true"),
      "hotkey", this.rule("hotkey", ""),
      "wintitle", this.rule("text", ""),
      "matchmode", this.rule("enum", "contains", "", "", ["contains", "contain", "2", "exact", "3", "startswith", "prefix", "1", "regex", "regexp", "regular"]),
      "target", this.rule("text", ""),
      "args", this.rule("text", ""),
      "workingdir", this.rule("text", ""),
      "processname", this.rule("text", ""),
      "wakehotkey", this.rule("text", ""),
      "detecthidden", this.rule("bool", "false"),
      "waitseconds", this.rule("number", "3", 0, 120),
      "runasadmin", this.rule("bool", "false")
    )
    this.validateKnownFields(fileName, section, rules)

    enabled := this.readBoolValue(section, "enabled", true)
    hotkey := this.readValue(section, "hotkey", "")
    winTitle := this.readValue(section, "winTitle", "")
    target := this.readValue(section, "target", "")
    matchMode := StrLower(this.readValue(section, "matchMode", "contains"))

    if enabled {
      if (hotkey = "") {
        this.addError(fileName, section.name, "hotkey", section.line, "启用的应用规则缺少快捷键。", "填写有效的 AHK 热键，或设置 enabled=false。")
      } else {
        this.addActiveHotkey(fileName, section, "hotkey", hotkey)
      }

      if (winTitle = "" && target = "") {
        this.addError(fileName, section.name, "target", section.line, "启用的应用规则必须配置 winTitle 或 target。", "填写窗口匹配条件或启动目标，或设置 enabled=false。")
      }
    }

    if (matchMode = "regex" && winTitle != "") {
      try {
        RegExMatch("", winTitle)
      } catch Error {
        entry := this.getEntry(section, "wintitle")
        this.addError(fileName, section.name, "winTitle", IsObject(entry) ? entry.line : section.line, "winTitle 不是有效的 AutoHotkey 正则表达式。", "修正正则语法，或将 matchMode 改为 contains、exact 或 startsWith。")
      }
    }

    if (enabled && target != "") {
      this.validateAppTarget(fileName, section, target)
    }

    workingDir := this.readValue(section, "workingDir", "")
    if (enabled && workingDir != "") {
      this.validateWorkingDirectory(fileName, section, workingDir)
    }
  }

  validateImeSection(fileName, section) {
    sectionKey := StrLower(section.name)
    if (sectionKey = "general") {
      rules := Map(
        "enabled", this.rule("bool", "true"),
        "profile", this.rule("enum", "microsoftPinyin", "", "", ["microsoftpinyin", "ms-pinyin", "ms_pinyin", "wechatinput", "wechat", "weixin", "doubaoinput", "doubao"]),
        "switchmethod", this.rule("enum", "profile default", "", "", ["dll", "lshift", "leftshift", "rshift", "rightshift", "ctrlspace", "ctrl+space", "controlspace"]),
        "checktimeout", this.rule("integer", "500", 1, 10000),
        "cnconversionmode", this.rule("integer", "profile default", 0, 4294967295)
      )
      this.validateKnownFields(fileName, section, rules)
      return
    }

    if (sectionKey = "appdefaults") {
      rules := Map(
        "enabled", this.rule("bool", "false"),
        "interval", this.rule("integer", "100", 50, 60000),
        "focusdelay", this.rule("integer", "80", 0, 60000)
      )
      this.validateKnownFields(fileName, section, rules)
      return
    }

    if (sectionKey = "appdefault.toenglish" || sectionKey = "appdefault.tochinese") {
      rules := Map(
        "enabled", this.rule("bool", "true"),
        "processnames", this.rule("processNames", ""),
        "switchmethod", this.rule("enum", "general.switchMethod", "", "", ["dll", "lshift", "leftshift", "rshift", "rightshift", "ctrlspace", "ctrl+space", "controlspace"])
      )
      this.validateKnownFields(fileName, section, rules)
      return
    }

    if (SubStr(sectionKey, 1, 7) = "hotkey.") {
      if (StrLen(section.name) <= 7) {
        this.addError(fileName, section.name, "", section.line, "输入法热键 section 缺少名称。", "使用 [hotkey.<名称>]。")
      }
      rules := Map(
        "enabled", this.rule("bool", "true"),
        "hotkey", this.rule("hotkey", ""),
        "targetstate", this.rule("enum", "", "", "", ["cn", "chinese", "zh", "中文", "en", "english", "英文", "toggle", "switch", "切换"]),
        "processnames", this.rule("processNames", ""),
        "passthrough", this.rule("bool", "false"),
        "switchmethod", this.rule("enum", "general.switchMethod", "", "", ["dll", "lshift", "leftshift", "rshift", "rightshift", "ctrlspace", "ctrl+space", "controlspace"]),
        "sendafterswitch", this.rule("text", "")
      )
      this.validateKnownFields(fileName, section, rules)

      if (this.imeModuleEnabled && this.readBoolValue(section, "enabled", true)) {
        hotkey := this.readValue(section, "hotkey", "")
        targetState := this.readValue(section, "targetState", "")
        if (hotkey = "") {
          this.addError(fileName, section.name, "hotkey", section.line, "启用的输入法规则缺少快捷键。", "填写有效的 AHK 热键，或设置 enabled=false。")
        } else {
          this.addActiveHotkey(fileName, section, "hotkey", this.buildImeHotkeyName(hotkey, this.readBoolValue(section, "passThrough", false)))
        }
        if (targetState = "") {
          this.addError(fileName, section.name, "targetState", section.line, "启用的输入法规则缺少目标状态。", "填写 CN、EN 或 TOGGLE，或设置 enabled=false。")
        }
      }
      return
    }

    this.addError(fileName, section.name, "", section.line, "不支持此 section。", "使用 [general]、[appDefaults]、[appDefault.toEnglish]、[appDefault.toChinese] 或 [hotkey.<名称>]。")
  }

  validateWinToolsSection(fileName, section) {
    sectionKey := StrLower(section.name)
    if (sectionKey = "windowinfo") {
      rules := Map(
        "enabled", this.rule("bool", "false"),
        "hotkey", this.rule("hotkey", ""),
        "copytoclipboard", this.rule("bool", "true")
      )
      this.validateKnownFields(fileName, section, rules)
      if this.readBoolValue(section, "enabled", false) {
        hotkey := this.readValue(section, "hotkey", "")
        if (hotkey = "") {
          this.addError(fileName, section.name, "hotkey", section.line, "启用的窗口信息工具缺少快捷键。", "填写有效的 AHK 热键，或设置 enabled=false。")
        } else {
          this.addActiveHotkey(fileName, section, "hotkey", hotkey)
        }
      }
      return
    }

    if (sectionKey = "windowcontrol") {
      rules := Map(
        "enabled", this.rule("bool", "false"),
        "closehotkey", this.rule("hotkey", ""),
        "nexthotkey", this.rule("hotkey", ""),
        "previoushotkey", this.rule("hotkey", ""),
        "switchmode", this.rule("enum", "managed", "", "", ["managed", "system", "alttab", "windows"]),
        "waitseconds", this.rule("number", "1", 0, 120),
        "previewseconds", this.rule("number", "0.6", 0, 60),
        "previewmaxitems", this.rule("integer", "8", 1, 50),
        "previewfontsize", this.rule("integer", "16", 6, 72),
        "previewwidth", this.rule("integer", "760", 200, 2000)
      )
      this.validateKnownFields(fileName, section, rules)

      if this.readBoolValue(section, "enabled", false) {
        enabledCount := 0
        for fieldName in ["closeHotkey", "nextHotkey", "previousHotkey"] {
          hotkey := this.readValue(section, fieldName, "")
          if (hotkey = "") {
            continue
          }
          enabledCount += 1
          this.addActiveHotkey(fileName, section, fieldName, hotkey)
        }
        if !enabledCount {
          this.addError(fileName, section.name, "closeHotkey", section.line, "启用的窗口管理工具没有配置任何快捷键。", "至少填写 closeHotkey、nextHotkey 或 previousHotkey 之一，或设置 enabled=false。")
        }
      }
      return
    }

    this.addError(fileName, section.name, "", section.line, "不支持此 section。", "使用 [windowInfo] 或 [windowControl]。")
  }

  validateKeyMapSection(fileName, section) {
    sectionKey := StrLower(section.name)
    if (SubStr(sectionKey, 1, 7) != "keymap." || StrLen(section.name) <= 7) {
      this.addError(fileName, section.name, "", section.line, "不支持此 section。", "使用 [keyMap.<名称>]。")
      return
    }

    rules := Map(
      "enabled", this.rule("bool", "true"),
      "hotkey", this.rule("hotkey", ""),
      "sendkeys", this.rule("text", "")
    )
    this.validateKnownFields(fileName, section, rules)

    if this.readBoolValue(section, "enabled", true) {
      hotkey := this.readValue(section, "hotkey", "")
      sendKeys := this.readValue(section, "sendKeys", "")
      if (hotkey = "") {
        this.addError(fileName, section.name, "hotkey", section.line, "启用的按键映射缺少触发快捷键。", "填写有效的 AHK 热键，或设置 enabled=false。")
      } else {
        this.addActiveHotkey(fileName, section, "hotkey", hotkey)
      }
      if (sendKeys = "") {
        this.addError(fileName, section.name, "sendKeys", section.line, "启用的按键映射缺少发送内容。", "填写 AHK Send 按键串，或设置 enabled=false。")
      }
    }
  }

  validateKnownFields(fileName, section, rules) {
    for keyName, entry in section.keys {
      if !rules.Has(keyName) {
        this.addError(fileName, section.name, entry.name, entry.line, "字段名不受支持。", "检查拼写并仅使用该 section 支持的字段。")
        continue
      }
      this.validateField(fileName, section, entry, rules[keyName])
    }
  }

  validateField(fileName, section, entry, rule) {
    value := entry.value
    valueLower := StrLower(value)
    valid := true

    switch rule.type {
      case "bool":
        valid := this.valueInList(valueLower, ["1", "0", "true", "false", "yes", "no", "on", "off"])
        if !valid {
          this.addError(fileName, section.name, entry.name, entry.line, "布尔值无效。", "使用 true/false、yes/no、on/off 或 1/0。")
        }
      case "number", "integer":
        numberPattern := rule.type = "integer" ? "^\+?\d+$" : "^\+?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$"
        if !RegExMatch(value, numberPattern) {
          this.addError(fileName, section.name, entry.name, entry.line, "数值格式无效。", "填写合法数值；允许范围为 " rule.minimum " 到 " rule.maximum ".")
          return
        }
        try {
          numericValue := value + 0
        } catch Error {
          this.addError(fileName, section.name, entry.name, entry.line, "数值无法解析。", "填写允许范围内的十进制数。")
          return
        }
        if (numericValue < rule.minimum || numericValue > rule.maximum) {
          this.addError(fileName, section.name, entry.name, entry.line, "数值超出允许范围。", "填写 " rule.minimum " 到 " rule.maximum " 之间的值。")
        }
      case "enum":
        valid := this.valueInList(valueLower, rule.values)
        if !valid {
          this.addError(fileName, section.name, entry.name, entry.line, "字段值不受支持。", "使用当前配置文档列出的有效值。")
        }
      case "processNames":
        if (value != "") {
          normalized := StrReplace(StrReplace(StrReplace(value, "，", "|"), ",", "|"), ";", "|")
          for processName in StrSplit(normalized, "|") {
            if (Trim(processName) = "") {
              this.addError(fileName, section.name, entry.name, entry.line, "进程名列表包含空项。", "用 |、逗号或分号分隔非空的进程名。")
              break
            }
          }
        }
      case "hotkey":
        if (value != "") {
          this.validateHotkeySyntax(fileName, section, entry, value)
        }
    }
  }

  validateHotkeySyntax(fileName, section, entry, hotkeyName) {
    try {
      Hotkey(hotkeyName, configValidatorNoop, "Off")
    } catch Error {
      this.addError(fileName, section.name, entry.name, entry.line, "AutoHotkey 不接受此快捷键语法。", "改用有效的 AHK v2 热键，例如 #m、#!n 或 Esc & a。")
    }
  }

  validateAppTarget(fileName, section, target) {
    expandedTarget := this.expandEnvironmentStrings(target)
    if RegExMatch(expandedTarget, "%[^%]+%") {
      entry := this.getEntry(section, "target")
      this.addError(fileName, section.name, "target", IsObject(entry) ? entry.line : section.line, "target 包含无法展开的环境变量。", "修正环境变量名称，或改用可用的本地绝对路径。")
      return
    }

    expandedTarget := this.stripOuterQuotes(expandedTarget)
    isAbsolutePath := RegExMatch(expandedTarget, "i)^(?:[a-z]:[\\/]|\\\\)")
    isUri := RegExMatch(expandedTarget, "i)^[a-z][a-z0-9+.-]*:")
    isRelativePath := !isUri && (InStr(expandedTarget, "\") || InStr(expandedTarget, "/"))
    if (!isAbsolutePath && !isRelativePath) {
      return
    }

    targetPath := expandedTarget
    if (!isAbsolutePath && isRelativePath) {
      workingDir := this.stripOuterQuotes(this.expandEnvironmentStrings(this.readValue(section, "workingDir", "")))
      if (workingDir = "") {
        workingDir := this.baseDir
      } else if !RegExMatch(workingDir, "i)^(?:[a-z]:[\\/]|\\\\)") {
        workingDir := this.baseDir "\" workingDir
      }
      targetPath := workingDir "\" expandedTarget
    }

    if !FileExist(targetPath) {
      entry := this.getEntry(section, "target")
      this.disabledAppTargets[StrLower(section.name)] := true
      if (this.readValue(section, "winTitle", "") != "") {
        fallbackMessage := "本地启动目标不存在；该规则仍可聚焦匹配窗口，但不会尝试启动目标。请更新路径或安装应用。"
      } else {
        fallbackMessage := "本地启动目标不存在且未配置 winTitle；该应用规则将停用。请更新路径、添加 winTitle 或安装应用。"
      }
      this.warnings.Push(this.formatLocation(fileName, section.name, "target", IsObject(entry) ? entry.line : section.line) fallbackMessage)
    }
  }

  validateWorkingDirectory(fileName, section, workingDir) {
    expandedDirectory := this.stripOuterQuotes(this.expandEnvironmentStrings(workingDir))
    if RegExMatch(expandedDirectory, "%[^%]+%") {
      entry := this.getEntry(section, "workingdir")
      this.addError(fileName, section.name, "workingDir", IsObject(entry) ? entry.line : section.line, "workingDir 包含无法展开的环境变量。", "修正环境变量名称，或清空 workingDir 使用默认工作目录。")
      return
    }

    directoryPath := expandedDirectory
    if !RegExMatch(directoryPath, "i)^(?:[a-z]:[\\/]|\\\\)") {
      directoryPath := this.baseDir "\" directoryPath
    }
    if !InStr(FileExist(directoryPath), "D") {
      entry := this.getEntry(section, "workingdir")
      this.addError(fileName, section.name, "workingDir", IsObject(entry) ? entry.line : section.line, "workingDir 不是可用目录。", "改为现存目录，或清空该字段使用默认工作目录。")
    }
  }

  validateHotkeyConflicts() {
    for leftIndex, left in this.activeHotkeys {
      leftShape := this.normalizeHotkey(left.name)
      for rightIndex, right in this.activeHotkeys {
        if (rightIndex <= leftIndex) {
          continue
        }
        if this.hotkeyShapesConflict(leftShape, this.normalizeHotkey(right.name)) {
          leftLocation := this.formatLocation(left.file, left.section, left.field, left.line)
          rightLocation := this.formatLocation(right.file, right.section, right.field, right.line)
          this.errors.Push(leftLocation "与 " rightLocation " 使用冲突的热键；请为其中一项改用不同触发键。")
        }
      }
    }
  }

  normalizeHotkey(hotkeyName) {
    parts := StrSplit(hotkeyName, " & ")
    strokes := []
    for part in parts {
      strokes.Push(this.normalizeStroke(part))
    }
    return { strokes: strokes }
  }

  normalizeStroke(strokeText) {
    remaining := Trim(strokeText)
    wildcard := false
    while (remaining != "" && InStr("~*$", SubStr(remaining, 1, 1))) {
      if (SubStr(remaining, 1, 1) = "*") {
        wildcard := true
      }
      remaining := SubStr(remaining, 2)
    }

    modifiers := ""
    while (remaining != "" && InStr("#!^+", SubStr(remaining, 1, 1))) {
      modifier := SubStr(remaining, 1, 1)
      if !InStr(modifiers, modifier) {
        modifiers .= modifier
      }
      remaining := SubStr(remaining, 2)
    }

    orderedModifiers := ""
    for modifier in ["#", "!", "^", "+"] {
      if InStr(modifiers, modifier) {
        orderedModifiers .= modifier
      }
    }

    keyName := StrLower(RegExReplace(Trim(remaining), "\s+", " "))
    if (keyName = "enter") {
      keyName := "return"
    } else if (keyName = "escape") {
      keyName := "esc"
    }
    if (keyName = "control") {
      keyName := "ctrl"
    } else if (keyName = "lcontrol") {
      keyName := "lctrl"
    } else if (keyName = "rcontrol") {
      keyName := "rctrl"
    } else if (keyName = "backspace") {
      keyName := "bs"
    } else if (keyName = "delete") {
      keyName := "del"
    } else if (keyName = "insert") {
      keyName := "ins"
    } else if (keyName = "pageup") {
      keyName := "pgup"
    } else if (keyName = "pagedown") {
      keyName := "pgdn"
    }
    return { key: keyName, modifiers: orderedModifiers, wildcard: wildcard }
  }

  hotkeyShapesConflict(left, right) {
    leftCount := left.strokes.Length
    rightCount := right.strokes.Length
    if (leftCount = 2 && rightCount = 2) {
      return this.strokesOverlap(left.strokes[1], right.strokes[1]) && this.strokesOverlap(left.strokes[2], right.strokes[2])
    }
    if (leftCount = 1 && rightCount = 1) {
      return this.strokesOverlap(left.strokes[1], right.strokes[1])
    }
    if (leftCount = 2) {
      return this.sameStrokeKey(left.strokes[1], right.strokes[1]) || this.sameStrokeKey(left.strokes[2], right.strokes[1])
    }
    return this.sameStrokeKey(left.strokes[1], right.strokes[1]) || this.sameStrokeKey(left.strokes[1], right.strokes[2])
  }

  sameStrokeKey(left, right) {
    return left.key != "" && left.key = right.key
  }

  strokesOverlap(left, right) {
    if (left.key = "" || right.key = "" || left.key != right.key) {
      return false
    }
    if (!left.wildcard && !right.wildcard) {
      return left.modifiers = right.modifiers
    }
    if (left.wildcard && right.wildcard) {
      ; 两个通配热键都允许额外修饰键，同时按下双方要求的修饰键时会重叠。
      return true
    }

    wildcardStroke := left.wildcard ? left : right
    otherStroke := left.wildcard ? right : left
    for modifier in StrSplit(wildcardStroke.modifiers) {
      if !InStr(otherStroke.modifiers, modifier) {
        return false
      }
    }
    return true
  }

  addActiveHotkey(fileName, section, fieldName, hotkeyName) {
    entry := this.getEntry(section, fieldName)
    this.activeHotkeys.Push({
      file: fileName,
      section: section.name,
      field: fieldName,
      line: IsObject(entry) ? entry.line : section.line,
      name: hotkeyName
    })
  }

  buildImeHotkeyName(hotkeyName, passThrough) {
    hotkeyName := Trim(hotkeyName)
    if InStr(hotkeyName, " & ") {
      return (passThrough && SubStr(hotkeyName, 1, 1) != "~") ? "~" hotkeyName : hotkeyName
    }
    if !InStr(hotkeyName, "$") {
      hotkeyName := "$" hotkeyName
    }
    if (passThrough && !InStr(hotkeyName, "~")) {
      hotkeyName := "~" hotkeyName
    }
    return hotkeyName
  }

  rule(type, defaultValue := "", minimum := "", maximum := "", values := "") {
    return { type: type, defaultValue: defaultValue, minimum: minimum, maximum: maximum, values: values }
  }

  readValue(section, keyName, defaultValue := "") {
    entry := this.getEntry(section, keyName)
    return IsObject(entry) ? entry.value : defaultValue
  }

  readBoolValue(section, keyName, defaultValue := false) {
    value := StrLower(this.readValue(section, keyName, defaultValue ? "true" : "false"))
    return value = "1" || value = "true" || value = "yes" || value = "on"
  }

  getEntry(section, keyName) {
    keyName := StrLower(keyName)
    return section.keys.Has(keyName) ? section.keys[keyName] : ""
  }

  valueInList(value, values) {
    for allowedValue in values {
      if (value = StrLower(allowedValue)) {
        return true
      }
    }
    return false
  }

  expandEnvironmentStrings(value) {
    if !InStr(value, "%") {
      return value
    }
    try {
      requiredChars := DllCall("ExpandEnvironmentStringsW", "str", value, "ptr", 0, "uint", 0, "uint")
      if !requiredChars {
        return value
      }
      expandedBuffer := Buffer(requiredChars * 2, 0)
      writtenChars := DllCall("ExpandEnvironmentStringsW", "str", value, "ptr", expandedBuffer, "uint", requiredChars, "uint")
      return writtenChars ? StrGet(expandedBuffer) : value
    } catch Error {
      return value
    }
  }

  stripOuterQuotes(value) {
    if (StrLen(value) >= 2 && SubStr(value, 1, 1) = '"' && SubStr(value, -1) = '"') {
      return SubStr(value, 2, StrLen(value) - 2)
    }
    return value
  }

  addError(fileName, sectionName, keyName, lineNumber, problem, fix) {
    this.errors.Push(this.formatLocation(fileName, sectionName, keyName, lineNumber) problem " 建议：" fix)
  }

  formatLocation(fileName, sectionName, keyName, lineNumber) {
    location := "config\" fileName
    if (lineNumber > 0) {
      location .= ":" lineNumber
    }
    if (sectionName != "") {
      location .= " [" sectionName "]"
    }
    if (keyName != "") {
      location .= " " keyName
    }
    return location ": "
  }
}

configValidatorNoop(*) {
}
