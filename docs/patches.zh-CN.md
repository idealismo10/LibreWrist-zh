# 补丁

> 中文翻译版 · 原文：[docs/patches.md](patches.md) · 随镜像同步更新，如有偏差以英文原文为准。

这些补丁是**数据**：`catalogue/catalogue.json`（格式见下文）由 `scripts/superpatcher.py`（`superpatcher/patterns.py` 加上 `superpatcher/engine.py` 中具名的操作）解释执行，并遵循同一文件里保存的一份**有序**配置档（`gms`、`alarm`）。目录从不包含代码，因此另一套引擎（Android 应用）也能解释同一份文件；它会被发布并签名（见下文「目录」一节）。每个模式都锚定在官方 APK 中确实存在的字符串或签名上（日志字符串、语义化的方法名、pref 键、SDK 调用签名），而不是混淆后的名字，因此能在不同构建之间改名后依然存活。配置档里列出却不匹配的模式会让构建中止（每个列出的模式都隐含是必需的）：缺了某个补丁的 APK 绝不会被签名。

官方输入（哈希已对照 `apks/SHA256SUMS` 校验）：SHM 手机版 **1.5.3.011** 和 SHM 手表版 **1.5.2.009**。SHM 使用配置档 `gms`（手表与手机之间的原生 GMS Data Layer，无需 PC）；`alarm` 构建闹钟应用的分支版（见下文）。PC 中继方案已放弃。

```bash
python3 scripts/superpatcher.py analyze <official.apk>            # 该配置档会打哪些补丁
scripts/build_shm_phone.sh        # -> $DIST_DIR/shm-phone-1.5.3.011-gms.apk
scripts/build_shm_watch.sh        # -> $DIST_DIR/shm-watch-1.5.2.009-gms.apk
```

## 目录

`catalogue/catalogue.json`（缩进 2，保留键顺序；由 `scripts/catalogue.py` 写入）：

```
{ "schema": 2, "serial": N, "minAppVersion": 1,
  "inputs":   [ ...copy of apks/inputs.json "inputs" (scripts/catalogue.py sync-inputs) ],
  "families": [ {"id", "package", "markerClass"?}, ... ],       first match wins
  "profiles": { "<name>": {"description", "families": {"<family>": ["<pattern id>", ...]},
                           "inject": {"<family>": ["<injection name>", ...]}} },
  "patterns": { "<id>": {"families": [...] | "*", "title", "description", "optional": false,
                         "optionGroup"?: "<kebab-case group>", "offByDefault"?: true,
                         "ops": [ {"op": "<name>", ...args}, ... ]} },
  "outputs", "installOrder", "grants", "stockAppsToDisable": install section, see below,
  "apps", "strings", "platform": what the app shows and which platform packages it knows (schema 2) }
```

- **安装部分**（顶层，同一文件）：要安装什么、怎么安装，供驱动安装的应用使用。它同样是数据，凡是可能进入 `adb shell` 命令行的值，都会由 `validate_catalogue` 按严格的白名单正则校验（未知的 kind 或字段会被拒绝）：

  ```
  "outputs":      [ {"id", "device": "phone"|"watch", "package",
                     "from": {"input": "<inputs id>", "profile": "<profile>"}      (patched APK)
                           | {"ownApp": "<repo-relative dir>"} } ],               (our own app)
  "installOrder": [ {"output": "<output id>", "then"?: "userOnboarding"} ],   every output once
  "grants":       { "<output id>": [ <grant>, ... ] },
  "stockAppsToDisable": [ {"device", "package", "optional": bool, "reason", "replacedBy"?: "<output id>"} ]
  ```

  - `outputs[].package` 是所构建 APK 的包名；`${PKG_PREFIX}` 是唯一的占位符。`from.input` 必须面向与输出相同的设备，且其模式要出现在 `from.profile` 中。`(device, package)` 唯一。
  - `installOrder` 恰好列出每个输出一次；`then` 是应用在该次安装之后执行的后续动作（`userOnboarding` = 用户完成应用内的引导）。
  - `grants`：封闭的 kind 集合，每种都恰好带这些字段，外加可选的 `"optional": true`（尽力而为 / 推荐）、`"note"`（一行，≤ 300 字符；技术性备注）和 `"why"`（`strings.en` 的一个键：展示给用户的通俗理由）：

    | `kind` | 字段 | 含义（adb 等价命令） |
    |---|---|---|
    | `permission` | `name` | 运行时权限（`pm grant <pkg> <name>`） |
    | `appop` | `op`、`mode` = `allow` | `appops set <pkg> <op> allow` |
    | `notificationListener` | `component` | `cmd notification allow_listener <pkg>/<class>`；要么是 `.Class`（相对于输出包名），要么是完全限定的类名——裸类名会被拒绝，因为 `ComponentName` 无法解析它 |
    | `deviceIdleWhitelist` | 无 | `dumpsys deviceidle whitelist +<pkg>` |
    | `secureSetting` | `key`、`value` | `settings put secure <key> <value>` |
    | `globalSetting` | `key`、`value` | 把 `value` 追加到 `settings get global <key>` 返回的逗号分隔列表（保留外来条目，然后 `settings put global <key> '<current>,<value>'`），并强制停止输出，好让新值在进程启动时被读取 |

    正则：permission `^[a-zA-Z][\w.]*$`，appop `^[A-Z][A-Z0-9_]*$`，设置键 `^[a-z][a-z0-9_]*$`，值 `^\w[\w.-]{0,63}$`（不能以 `-` 开头，`settings` 会把它当作选项），component 为 `.Class` 或 `fully.qualified.Class`（不含 `$`），包名 `^[a-zA-Z]\w*(\.[a-zA-Z]\w*)+$`（展开之后）；`globalSetting` 的值是另一套更窄的集合 `^L[a-zA-Z0-9_/$-]{0,127}$`（即隐藏 API 豁免列表里出现的 ART 成员签名前缀）。`grants` 的键是输出 id；没有授权的输出为空列表。每次重装之后都会重新授予。没有任何授权会改动设备级用户设置：`shm-watch` 上原先可选的 `secureSetting doze_always_on=0` 已被去掉（serial 22），因为 ECG 并不需要它。在 `doze_always_on` 仍读作 `0` 的手表上，补丁器的还原会把它设回 `1`，并移除我们的 `hidden_api_blacklist_exemptions` 条目（见下文的 `globalSetting` 授权）。（下文 `shm-watch` 上的 `globalSetting` 豁免是唯一有意为之的例外：它是隐藏 API 成员前缀的列表，而不是 `secure` 用户偏好，而且只会被追加，绝不会被覆盖。）
  - `stockAppsToDisable`：应在设备上停用的原版系统应用（`pm disable-user --user 0 <package>`）；`optional` 的应用只作提议，不被强制。`replacedBy` 指明替代该原版应用的输出（当该输出未被构建时，这一步会跳过）。
  - `outputs[]` 还可以携带（schema 2，全部可选）：`start` = `{"receiver": ".Class", "action": "<action>", "switches"?: {"<extra>": "<app id>"}}`（启动已安装桥接的广播；action 中允许 `${PKG_PREFIX}`；`switches` 把布尔型 intent extra 名称 `[a-z][A-Za-z0-9]*` 映射到某个 `optional` 应用的 id：只有当该应用被关闭且针对手表提供时，补丁器才发送 `--ez <extra> false`，否则发送 `true`）、`companionLink`（应用会与配套应用通信）、`knownSigner`（可以用目录自身之外的密钥签名）、`statusAuthority`（应用发布其状态所用的 content authority；允许 `${PKG_PREFIX}`）、`singleCopy`（位于另一包前缀下的副本属于残留）以及 `chinaFrom` = `{"input", "profile"}`（只用于带 `from.input` 的输出：当应用的中国模式开启时，输出改从这个来源获取并构建，而不是 `from`；输出 id、包名、安装、授权和自检保持不变。该输入必须存在，`package` 和 `target` 与 `from` 的输入相同，并且与它不同；配置档必须存在，并覆盖与 `from.profile` 相同的系列。Samsung Health+ 就用它：`shealth-phone-cn` + `shealth-cn`，即不带 Local-only 和中国账号模式的中国版构建）。

- **schema 2 顶层键**（应用读取这些，而不是硬编码；不认识该 schema 的引擎会拒绝这份文件）：
  - `apps`：`[{"id", "outputs": [<output id>, ...], "optional": bool, "icon"}]`，面向用户的分组，按应用展示它们的顺序排列。每个输出恰好属于一个应用；`icon` 取 `monitor-heart`、`favorite`、`alarm`、`swap` 之一。应用还可以携带 `"requires": [<app id>, ...]`（非空、互不相同、存在、不是自身、无循环，且两端均为 `optional`）：缺了那些应用它就无法工作，所以关掉其中一个也会让这个不安装，打开这个也会一并打开它们（手机闹钟应用需要桥接）。应用在一个地方完成这项计算（`LoadedCatalogue.effectiveSkipped`），`start.switches` 的 extra 也由它提供。
  - `strings`：`{"<locale>": {"<key>": "<text>"}}`，locale 是 BCP-47 标签（`en`、`es`、`id`、`zh-CN`、`zh-TW` 等）。`en` 是必需的，并包含所有键；其他 locale 只包含 `en` 中存在的键（缺失时应用回退到 `en`）。文本是纯单行 Unicode（不用 Android 转义，不含控制字符）。键的命名约定：`app.<id>.title` 与 `app.<id>.summary`、`output.<id>.label` 与 `.purpose`、`pattern.<id>.description`、`inject.<name>.title` 与 `.description`、`stock.<package>.label` 与 `.reason`，以及共享的授权理由 `grant.why.<name>`（由 `grants[].why` 引用）。校验器要求 `en` 中为每个应用和输出提供 `app.<id>.title`、`app.<id>.summary` 和 `output.<id>.label`，并且每个 `why` 都能解析。`scripts/migrate_catalogue_strings.py` 从应用的 `strings.xml` 文件生成了第一张表。
  - `platform`：三星平台事实，这样应用里就不必硬编码任何包名：`companionApp` = `{"package", "watchPlugins": [<package>, ...]}`（Galaxy Wearable 加上每个手表系列一个 watch 插件：waterplugin = Watch4/4 Classic/FE，heartplugin = Watch5/5 Pro，watch6plugin = Watch6/6 Classic，watch7plugin = Watch7/Ultra，watchuniteplugin = Watch8/8 Classic/Ultra 2025 及更新型号）；`healthPlatform` = `{"package", "settingsAction", "settingsComponent" ("pkg/.Class"), "titleViewId", "devModeViewId" ("ns:id/name"), "taps": 1..50, "requiredBy": [<output id>, ...]}`（用户开启其开发者模式的 Health Platform 服务；`requiredBy` 列出需要它的输出）；`logPackages` = `{"phone": [...], "watch": [...]}`（应用收集日志的包）；`revertSettings` = `[{"device", "kind": "secureSetting", "key", "default", "why"?}]`（还原时放回的设置；它移除的隐藏 API 豁免由 `globalSetting` 授权推导而来）。

- **系列识别**：第一条规则生效，要求其 `package` 等于 manifest 的 `package`，并且（若设置了 `markerClass`，即不含 `L`/`;` 的类类型）该类存在于任一 `smali*` 目录中。
- **配置档**：每个系列一份**有序**的模式 id 列表。`inject` 列出构建会合并进来的额外 smali 集合的名称（只列 id：那些代码单独分发，绝不放进目录）。
- **模式**：`ops` 按顺序运行；所有步骤的日志会拼接在一起。合并后的日志为空的模式会导致构建失败（除非它是 `optional`），任何抛异常的步骤同样如此。
- **可选模式**（`"optional": true`）：补丁器应用允许用户在它的「自定义」步骤中关掉它们；它们默认全部开启，其余每个模式都是必需的。被关闭的模式直接不运行（Kotlin 引擎里的 `PatchRequest.disabledPatterns`，`scripts/superpatcher.py` 里的 `--skip <id>`）；要求跳过必需或未知的 id 属于错误，而真正运行的模式仍遵守「锚点必须匹配，否则中止」的规则。可选模式是下文的最低年龄组、`shm-setup-network-gate`、下文的睡眠呼吸暂停组、`alarm-force-sound-vibrate`、`alarm-hide-launcher`、`alarm-relabel`、`shm-launcher-badge`、`shealth-launcher-badge`、`shealth-oobe-local` 和 `shealth-china-account-gate`。
- **默认关闭的模式**（`"offByDefault": true`，仅限可选模式）：除非用户打开，构建不会包含它们——补丁器应用第一次看到某个模式时就把它关掉（它会记住已经知道的可选 id，因此目录更新绝不会覆盖用户自己的选择），而 `scripts/build_shealth.sh` 除非以该 id 命名的环境变量为 `1`（`shealth-oobe-local` -> `SHEALTH_OOBE_LOCAL=1`），否则跳过它们。把标志改成 `false`（或删掉）即可让同一模式默认随构建启用。用到它的是 `shealth-oobe-local` 和 `shealth-china-account-gate`（见下文「三星健康」）。
- **选项组**（`"optionGroup": "<name>"`，仅限可选模式，至少两个成员）：组内成员跨输入始终一起开关，部分跳过属于错误。这些组是 `sleep-apnea`：`shm-sleep-apnea-support` 与 `shm-sleep-countries`（手机 SHM）配 `watch-apnea-country` 与 `watch-apnea-reeval-not-supported`（手表 SHM）；以及 `minimum-age`：`shm-min-age-22-to-16`（手机 SHM）配 `watch-min-age-22-to-16`（手表 SHM）。两个校验器（`superpatcher/patterns.py` 和 `Catalogue.kt`）都接受并对该字段做类型检查。
- **操作有名字也有文档**，在 `superpatcher/engine.py` 中（`OPS` 注册表；每个 `op_*` 函数的 docstring 就是它的语义契约，对 Kotlin 移植版同样适用）。未知的 op、未知或缺失的参数、错误的参数类型都属于硬错误。JSON 参数名用 camelCase（`fileRegex`）；目录中没有任何表达式、lambda 或任何形式的代码。
- **正则方言**：正则参数使用 Python `re` 语法。请限定在能与 `java.util.regex` 一一对应的子集内：命名分组写作 `(?P<name>...)`，反向引用写作 `(?P=name)`，JVM 解释器会分别改写成 `(?<name>...)` 和 `\k<name>`。不要使用仅 Python 支持的构造（条件分组、`(?L)`、`(?u)`）。
- **计数用 `expect` 断言**：可以是精确整数、`"atLeastOne"`（smali 操作的默认值）或 `"any"`（不作断言；用在候选可能并非每个构建都存在的场合，是有意为之）。结构化的 manifest 操作还会增加 `"eachListed"`（每个列出的名字恰好匹配一次，且没有其他匹配）。以类为目标的操作（`replaceInClass` 等）会自行断言其计数。
- **多行文本**（smali 片段）：凡操作接受 `text` 的地方，都可以是字符串或用 `"\n"` 连接的字符串列表。每行一个数组元素；若结尾需要换行，就用 `""` 结束列表，空行也用 `""` 元素。
- **占位符**：字符串值可以包含 `${PKG_PREFIX}`（例如 `com.example`）和 `${PKG_PATH}`（`com/example`），在操作运行前从 `config.env` 展开。除此之外没有别的东西会被模板化（`insertInMethodAtMatch` 的 `{{capture}}` 变量除外）。

操作（每行一个；完整契约见 docstring）：

| 操作 | 作用 |
|---|---|
| `insertAtMethodStart` | 在每个选中方法的 `.locals` 之后插入 smali（选择器：`fileRegex`、`fileAll`、`fileAny`、`sigRegex`、`sigExclude`、`bodyAll`、`bodyNone`）；可选 `needRegs`、`tail` |
| `returnSingleton` | 相同选择器；方法返回 `sget-object <其返回类型>-><field>` |
| `setMethodBody` | 相同选择器；替换整个方法体 |
| `insertInMethodAtMatch` | 相同选择器；带命名捕获的正则（以及枚举字段查找）+ 在分组 `at` 处插入的 `{{var}}` 模板 |
| `swapConst`、`enumOrdinalsZero` | 在匹配 `fileRegex` 的文件中做文本替换；把枚举序数常量改为 0 |
| `sweepStringCompareAutoTrue` | 与字符串常量的比较变成「值与自身比较」 |
| `forceConstAfterMove`、`forceInvokeResult` | 在 `move-result` 之后强制写入一个 `const/4`（在锚点之前 / 在指定的 invoke 之后） |
| `replaceConstStringExact`、`replaceAllInFilesWithAnchor` | 精确的 `const-string` 替换；在包含锚点的文件中替换文本 |
| `verifyClassContains`、`replaceInClass`、`replaceClassMethod`、`insertInClassMethod`、`removeSmaliDir` | 用于固定构建的类操作（每一个都会断言它找到了什么） |
| `resXmlReplaceString` | 在 `res/` 下独立的 XML 资源中（绝不涉及 manifest），把恰好等于 `old` 的 XML 属性值替换为 `new`；`expect` 统计被改动的文件数。Python 引擎遍历解码后的 `res/**/*.xml`（不含 `values*`）；应用引擎按内容（块头加上原始字节中的字符串）查找编译后的 XML 条目，因此从不加载 resources.arsc |
| `adaptiveIconBadge` | `layers` 把 `foreground` / `monochrome` 映射到一组路径规格（`pathData` 加上可选的 `fillColor`、`strokeColor`（`#AARRGGBB`）、`strokeWidth`、`strokeLineCap`、`strokeLineJoin`）。`res/` 下根为 `adaptive-icon` 的每个独立 XML 资源都是候选；在每个存在的、列出的层（根的直接子元素）中，内容会变成含两个条目的 `layer-list`：原始 drawable（它的 `android:drawable` 属性，或它唯一的行内子元素，被移入第一个条目）和一个 108x108dp 的 `vector`，每个规格对应一个 `path`，从而在启动器图标上画一个小角标。不存在的层会跳过；既不是 drawable 属性也不是单个子元素的层，或已经带有角标的层，会导致失败；`expect` 统计被改动的文件数。两个引擎都按 aapt2 赋予的类型写入这些值（dp 尺寸、浮点 viewport 与描边宽度、ARGB 颜色、枚举写为整数）；应用引擎像 `resXmlReplaceString` 那样按内容查找编译后的 XML，因此从不加载 resources.arsc |
| `addStringResources` | 向 `res/values*/strings.xml` 添加一个 `<string>` |
| `defineResourceEntry` | 在资源 `id`（`0x` + 8 位十六进制）处定义 `type/name`，在默认配置中值为 `@null`；若类型 id 不匹配、该槽位已在任何配置中定义，或名称已存在，则失败 |
| `manifestRebrand`、`manifestAddQueryPackage` | 对 `AndroidManifest.xml` 做文本编辑（确切语义见 docstring） |
| `manifestExpect`、`manifestRemove`、`manifestSetAttr`、`manifestRemoveAttr`、`manifestAddChild` | 结构化的 manifest 编辑：选择元素（`path`、`attr`、`attrIn`、`simpleNameIn`、`parentAttr`、`hasChild`），断言数量，然后执行操作 |

**添加补丁** = 在 `catalogue/catalogue.json` 中加一个模式条目 + 在配置档里加上它的 id（顺序很重要）+ 在本文件中加一条说明。然后运行 `python3 scripts/catalogue.py check`（它会校验每个操作和参数、交叉引用，以及每个模式都被某个配置档用到），运行测试，并签名（`scripts/catalogue.py sign`）。如果某个锚点在新 APK 版本上不再匹配，引擎会失败，绝不会悄悄继续。

**签名**：先运行一次 `scripts/catalogue.py genkey`（在 `$CATALOGUE_KEY` 生成 ECDSA P-256 密钥，公钥为 `catalogue/catalogue.pub`），之后每次改动都运行 `scripts/catalogue.py sign`（它会递增 `serial` 并写出 `catalogue/catalogue.json.sig`，即 DER ECDSA/SHA-256 签名；用 `scripts/catalogue.py verify` 验证）。

**发布目录更新**（无需发布应用）：改动目录，运行 `scripts/catalogue.py check`、`scripts/catalogue.py sign`（递增 `serial`），提交 `catalogue.json` 和 `catalogue.json.sig` 并推送。以 `CATALOGUE_URL`（config.env；指向原始 `catalogue/` 目录的 https 基地址，会导出给 Gradle）构建的补丁器应用，在显示主页时检查 `<CATALOGUE_URL>/catalogue.json` 和 `.sig`，每天最多一次，或从主页菜单按需检查。只有满足以下条件才接受下载：签名能用*随应用附带的* `catalogue.pub` 验证（密钥永远不下载）、serial 高于此前接受过的最高值、且 `minAppVersion` 匹配（当更新需要新的引擎操作时，就提高 `minAppVersion`）。被接受的文件保存在应用的私有存储中，从下一次在没有构建运行时显示主页开始使用，或者从下次启动开始；serial 更高的附带目录（应用更新）会替换已存储的那份。只有当新的 serial 改变了某个输入的哈希或用户上次构建的补丁时，主页才会提供「更新」；不会自动下载任何东西（用户在「获取」界面获取有变化的输入，然后重新构建）。绝不要用这种方式轮换密钥：新密钥需要新的应用发布版。

`minAppVersion` 是 45，因为目录用到了 `outputs[].chinaFrom` 和一个带 `obtain.yyb` 的输入：CI run 45 之前构建的应用不认识它们，因此只会用国际版输入构建 Samsung Health+，不提供中国版下载。run 45 正是同时加入这两者的发布版。

**引擎改动的回归基准**：用同一个 `PKG_PREFIX` 分别构建改动前和改动后的全部产物，然后运行 `scripts/oracle_decoded_diff.sh <distBefore> <distAfter>`，用 apktool 解码两者，必须报告没有差异。

这里的用词是互通性用语：*vendor override*（厂商覆盖）、*regional check disabled*（地区检查已禁用）、*exemption*（豁免）。所有改动都施加在所有者自己 APK 的本地副本上，用本地密钥重新签名，绝不会再次分发。

## SHM 手机版 1.5.3.011

施加顺序（`#` 列即目录 `gms` 配置档中的顺序）。

| # | 模式 id | 作用 | 为什么需要 |
|---|---|---|---|
| 1 | `generic-manufacturer-check` | 三星代码中（排除 androidx/google）的 `"samsung".contains/equals` 厂商检查变为自动为真 | 手机不是三星设备 |
| 2 | `generic-vendor-check` | `SsdkVendorCheck`：`"Samsung"` -> `"Android"`，比较自动为真 | 三星 SDK 的厂商检查 |
| 3 | `shm-min-age-22-to-16` | 最低年龄检查（`util/o.c0(age)`：当保存的出生日期加上 `age` 年后仍在未来时返回 true）始终使用 16：它的年龄参数（ECG/BP/IHRN 为 22，睡眠呼吸暂停经 `cj/n.F()` 为 22 或 18）在方法开头被覆写为 16（`insertAtMethodStart`，以 `DateOfBirth.isPastThanOrEqual`/`setYear` 调用为锚点） | TODO(owner)：记录个人使用的正当理由 |
| 4 | `shm-supported-type-ordinals` | `CommonConstants$SupportedType` 的拒绝序数（MCC/CSC/ALL/NO_SIM）塌缩为 0 | 地区检查已禁用 |
| 5 | `shm-region-supportedtype` | 返回 `SupportedType` 的地区检查始终返回 `.a`（受支持） | 地区检查已禁用 |
| 6 | `shm-region-countrylist` | 布尔型国家检查（列表包含 `"BH"`）返回 true | 地区检查已禁用 |
| 7 | `shm-root-packagevalidator` | `PackageValidator` 和证书校验方法返回 false | 重新签名后的应用不再匹配三星证书 |
| 8 | `shm-force-update-response` | `AppVersionCheckResponse`：failed/updateNeeded 为 false；版本名/版本号为非空 | 手表的应答可能不带 versionName；这个 NPE 会在握手途中杀掉进程 |
| 9 | `shm-force-update-pref` | 读取所需版本 pref 的方法返回 false | 没有强制更新门槛 |
| 10 | `shm-main-gates` | `checkSystem`/`updateVersionCheck` -> void；`isScreenLockEnabled` -> 成功 | 系统 / 版本 / 锁屏门槛 |
| 11 | `shm-setup-network-gate` | `checkNoNetworkError` -> void | 设置流程中没有 SIM/地区门槛 |
| 12 | `shm-sleep-apnea-support` | `isPhoneSupportSleepApnea` 强制为 true（move-result 之后的常量） | 地区检查已禁用 |
| 13 | `shm-sleep-countries` *（可选）* | 睡眠呼吸暂停 1.0 的国家检查（`util/o.g0()`，列表 `util/o.m`）返回 SA2.0 检查（`util/o.h0()`，列表 `util/o.n`）的取反，因此「支持睡眠呼吸暂停」的检查 `util/o.i0()`（SA1.0 或 SA2.0）在所有地方都为 true；主页功能列表（`ra/b`）注册 `SleepController`（睡眠标签页，呼吸暂停引导由它启动），睡眠内容提供者也通过其国家检查。两份厂商列表互不重叠，因此 SA2.0 国家保留厂商行为（SA2.0 模块版本、年龄 18），其他所有国家得到 SA1.0 | 地区检查已禁用：三星的睡眠列表有 79 个国家（例如没有 AR）；没有这个标签页，手表就永远收不到引导请求，呼吸暂停也一直关着 |
| 14 | `shm-home-tabs-fallback` | 主页功能列表（每个控制器一条，条件是它的按功能国家列表包含已保存的 SIM/网络国家）在缺少 `BloodPressureController` 时优先补上它，在没有 ECG 控制器（`EcgController`、`ECGIhrnController`、`Ecg2Controller`）时补上 `Ecg2Controller`；主页的 `TabLayout`（`CardContainerLayout.d(ConstraintLayout, FloatingBottomLayout, TabLayout, FloatingToolbarLayout)`）被隐藏，而不是以零个标签页去测量 | 地区检查已禁用：当国家为空或不在任何列表里（没有 SIM，或者国家不在任何列表中）时，主页会在标签指示器的 `onMeasure` 中因 `ArithmeticException: divide by zero` 崩溃；由于 `shm-bp-worldwide` 把 BP 放进每个列表，ECG 部分正是让未列出国家保留 ECG 的原因 |
| 15 | `shm-ihrn-countries` | ECG2 国家检查（`util/o.Y()`）对仅 ECG 的国家列表（`util/o.j`：LI、TR、RS、CN 以及另一个）也返回 true，而主页功能列表在该检查为真时跳过 `EcgController`，因此这些国家得到 `Ecg2Controller`（ECG 1.3 + IHRN）而不是 `EcgController`（ECG 1.1，无 IHRN） | 地区检查已禁用：当保存的国家只支持 ECG 时，IHRN 控制器从不启动，它的 Data Layer 通道也就从未建立，IHRN 设置项和开关永远不会出现在 ECG 卡片上；IHRN 同步和通知设置也受同一检查限制 |
| 16 | `shm-bp-worldwide` | 静态的 BP 国家检查（`util/o.Q()`，列表 `util/o.i`，经共享查找 `util/o.U`）返回 true，因此 BP 检查的每个调用方都能通过：主页功能列表（`ra/b` 中的 `BloodPressureController`）、BP 同步通道、BP 通知设置，以及引导时发送的手表 BP 模块状态（`requestModuleDisableState`） | 地区检查已禁用：BP 在每个国家都提供，包括未列出的国家和美国（不在三星的 BP 列表中） |
| 17 | `shm-provider-callers` | `SleepContentProvider.call`（睡眠呼吸暂停状态）和 `BpContentProvider.call`（BP 测量标志）接受 `${PKG_PREFIX}.shealth` 而不是 `com.sec.android.app.shealth` | 这些 provider 校验确切的调用方包名，因此它们拒绝了 Samsung Health+（"Not allowed package"）；原版三星健康反正也访问不到它们，因为它查询的是旧的 authority。它们的读取权限仍为签名级，所以 Samsung Health+ 必须用同一把密钥签名 |
| 18 | `phone-rebrand-gms` | 包名 -> `com.samsung.android.shealthmonitors`（manifest、权限、authority、精确的包名字符串、分享 URI） | 与手表应用相同的包名和证书：GMS Data Layer 只在 AppKey 相同的应用之间投递 |
| 19 | `shm-wear-trusted-peers` | 移除 `wear-trusted-peer-packages` meta-data（见手表表格） | 原因与手表上相同 |
| 20 | `shm-launcher-badge` *（可选）* | `adaptiveIconBadge`：自适应启动器图标在前景层和单色层的右下角加上一个小 LibreWrist 角标 | 在启动器中把打过补丁的应用与原版三星健康监测区分开 |
| 21 | `shm-samsung-health-link-off` *（可选）* | `SamsungHealthDataSyncManager.o`（`xa/l`，即 `(FragmentActivity, HashSet)` 请求）立即向监听器报告拒绝结果，并清空待处理的权限集合；启动写权限请求的两条呼吸暂停流程（`Sleep1SwitchView`、`ai/g`；`SleepAllSet`、`qh/y`）总是走「拥有呼吸暂停写权限」的路径（2 处），因此权限请求永远不会发出 | 健康监测通过随包附带的 Samsung Health Data SDK 绑定到原版三星健康，以便把读数复制进去。改名并重新签名的应用在那里不被识别：「所有权限」界面列不出任何数据类型，开关也没有作用，所以这个弹窗永远无法完成（[#12](https://github.com/LibreStatic/LibreWrist/issues/12)）。健康监测保有自己的数据，Samsung Health+ 通过 provider 读取它，因此没有信息丢失 |

配置档：全部都在 `gms` 里。已验证 [V]：解码后的结果（smali、manifest、资源）与所有者验证过的 `shm-phone-1.4.6.001-stock-mod-gms1` 构建完全相同（24 个补丁点；这是历史记录，来自 1.5.3.011 重新锚定之前、也早于 `shm-home-tabs-fallback` 和 `shm-ihrn-countries`（各多 2 处）及 `shm-bp-worldwide`（多 1 处）加入的时候）。

## SHM 手表版 1.5.2.009

| # | 模式 id | 作用 | 为什么需要 |
|---|---|---|---|
| 1 | `generic-manufacturer-check` | 同手机版（1 处，`y71`） | 厂商检查 |
| 2 | `watch-rebrand-coexist` | manifest 中的包名 -> `com.samsung.android.shealthmonitors`（package、权限、authority）以及代码中精确的包名字符串（图块包名） | 与系统 SHM 共存，并与手机共用 AppKey |
| 2b | `shm-wear-trusted-peers` | 移除 `wear-trusted-peer-packages` meta-data（原版包名 + 厂商证书）；手机上同一模式 | 有它时，手表的 Data Layer 不发布打过补丁的应用的 `capability_ecg`，手机 SHM 因此找不到兼容的手表；去掉它之后两个打过补丁的应用按包名和证书匹配 |
| 2c | `watch-gms-resources-anchor` | `defineResourceEntry` 定义 `anim` `0x7f010000`（`openshm_gms_resources_anchor`，`@null`） | 厂商构建剥掉了第一个资源 ID，却保留了一个名为 `com.samsung.android.shealthmonitor`（少一个 `s`）的资源表，与 manifest 包名不同。Google Play 服务从那个第一个 ID 推导应用的资源包名，ID 缺失时回退到 manifest 包名，找不到 `android_wear_capabilities` 数组，于是不注册任何 Wear capability，手机便报告没有兼容的手表 |
| 3 | `watch-queries-health-service` | manifest `<queries>` 声明 `com.samsung.android.service.health` | 健康追踪服务的包可见性 |
| 4 | `watch-companion-vendor` | `"samsung"` 配套应用匹配被强制为 true；READ_COMPANION_INFO 被拒的路径输出 TRUE | 为重新签名的应用提供配套应用厂商豁免 |
| 5 | `watch-alarm-system-app` | 把反射查找的 `setExactAlarmForSystemApp` 改成不存在的名字 | 重新签名的应用不是系统应用；SecurityException 会让进程被 IHRN 离体检测器杀掉；改用原版的 `setAlarmClock` 路径 |
| 6 | `watch-mobile-installed` | 「手机应用已安装」取值器（pref `application_installed_in_mobile`）返回 true | 打开 ECG 能力门槛 |
| 6b | `watch-min-age-22-to-16` *（可选，组 `minimum-age`）* | 在共享的出生日期检查中（记录 `has date of birth` 并调用 `DateOfBirth.isPastThanOrEqual` 的那个方法），该功能的最低年龄（22，呼吸暂停 2.0 为 18）在被读出后立即覆写为 16（`replaceAllInFilesWithAnchor`） | 手表应用会依据从手机同步来的出生日期自己做年龄检查，并在 ECG、BP 和呼吸暂停上显示「22 岁以下人群无法使用」；只补手机上的模式覆盖不到它 |
| 7 | `watch-ecg-sensor-adapter` | 传感器封装：类型 0x1b（ECG）始终可用，并通过 `EcgAdapter` 注册/注销；类型 0x25（IHRN）和 0x31（SpO2/呼吸暂停）通过 `WatchOverrides.sensorAvailability` 获得可用性豁免 | 重新签名的应用够不到特权 ECG 传感器；ECG 来自健康追踪服务，经我们自己的客户端（见 [health-sdk.md](health-sdk.zh-CN.md)） |
| 7b | `watch-sensor-unregister-compat` | 直接的 `SemSensorManager.unregisterListener(listener, int)` 调用（2 处，位于引用 `SemSensorManager` 的文件；锚点是类引用，因为 `watch-bp-sensor-adapter` 之后会改写其中一个 `registerListener` 调用）改走 `WatchOverrides.unregisterListener`，它通过反射挑出框架的重载（任意返回类型的 `(listener, int)`，否则 `(listener)`），并记录失败而不是抛出 | One UI 8 Watch 框架**拒绝**重新签名的应用调用 `SemSensorManager.unregisterListener`（见下文 `globalSetting`）：隐藏 API 强制执行让直接调用表现为 `NoSuchMethodError`（`api=blocked`），而反射回退也找不到重载，因为 `getMethods()` 同样会过滤隐藏成员。呼吸暂停的版本检测器（因 0x31 豁免而运行）在超时后注销，那个 `NoSuchMethodError` 逃出了它的 `catch Exception`，应用一打开就被关闭 |
| 7c | `watch-bp-attribute-guard` | 在 BP 路径的 HR 传感器启动处（`HrSensorImpl.start`，1.5.2.009 中类为 `xm0`），`SemHrSensorAttribute` 的构造改由 `WatchOverrides.makeHrSensorAttribute` 完成，它用反射构造，并在任何失败时返回 null（包括 `LinkageError`）；为 null 时该方法返回，跳过后面的 `setType`/`setDuration`/`setAttribute`/`registerListener` 调用 | 同样的隐藏 API 拒绝在这些手表上命中 `SemHrSensorAttribute.<init>()V`；未捕获的 `NoSuchMethodError` 让每次 BP 校准尝试都杀掉进程（一份日志里崩了 3 次）。有了这层保护，SHM 会走它正常的传感器错误路径 |
| 7d | `watch-bp-sensor-adapter` | 在 `BpManualSensorImpl` 中（以 `"Starting BpManualSensorImpl"` 为锚点），手动 BP 传感器的 `registerListener(listener, 0x1c)` 调用被替换为 `BpAdapter.start(listener, 0x1c)`（int 返回值本来就被丢弃，所以替换后返回 void）；注销经 `WatchOverrides.unregisterListener`（第 7b 行）到达 `BpAdapter.stop`，后者在反射回退之前先路由类型 0x1c | 重新签名的应用同样无法注册特权的手动 BP 传感器；BP 数据来自健康追踪服务的 PPG 绿光通道（见 [health-tracking-protocol.md](health-tracking-protocol.zh-CN.md) 4.4），按采样重新打包成 `SemBpManualSensorEvent`，携带 `green_raw` int——BP 使用方（`pl`）读取的唯一字段。封装类 `sa2` 与此无关：没有任何东西通过它注册 0x1c，注册是直接的（不像 ECG，那里封装类的返回值决定流程）。就在同一方法中稍早注册的传感器 24（HR）被有意保持原样：它的事件只为中止逻辑携带运动/质量标志，结果心率由原生库从 PPG 算出 |
| 7e | `watch-spo2-sensor-adapter` | 在传感器封装 `sa2` 中，封装转发给 `SemSensorManager` 的三个睡眠 SpO2 传感器（0x31）调用改由 `SpO2Adapter` 应答：`c`（registerListener）-> `SpO2Adapter.register`，`d`（setAttribute）-> `SpO2Adapter.setAttribute`，`e`（unregisterListener）-> `SpO2Adapter.unregister`，各自都是对 `type == 0x31` 的 `insertAtMethodStart` 守卫，在原始方法体之前返回（第 7 行的可用性豁免保留）；`WatchOverrides.unregisterListener` 把 0x31 路由到同一个 `unregister` | 重新签名的应用无法使用特权的睡眠 SpO2 传感器。适配器整夜从健康追踪服务记录原始红光/红外 PPG，自行计算每秒的值，并用 `SemSleepWatchSpO2SensorEvent` 应答版本查询、工作模式命令和 `getData(start, end)`。设计、包内容、模拟模式和测试驱动：[spo2-adapter.md](spo2-adapter.zh-CN.md) |
| 7f | `watch-ihrn-sensor-adapter` | 在传感器封装 `sa2` 中，不规则心律传感器（0x25）的 `c`（registerListener）和 `d`（setAttribute）改由 `IhrnAdapter.register` / `IhrnAdapter.setAttribute` 应答（对 `type == 0x25` 的 `insertAtMethodStart` 守卫，形式同第 7e 行）；`WatchOverrides.unregisterListener` 把 0x25 路由到 `IhrnAdapter.unregister`（第 7b 行会到达它）；第 7 行的可用性豁免保留 | 特权 IHRN 传感器（`SemSensorManager` 类型 37）对重新签名的应用是拒绝的（`registerListener` 失败，SHM 的看门狗会取消每一次采样）。适配器用健康追踪服务的绿光 PPG 和加速度计轨迹构造 SHM 自己的 IHRN 事件（一次一个采样，出现批量模式属性后每次事件 250 个）。设计、契约和未决的设备问题：[ihrn-adapter.md](ihrn-adapter.zh-CN.md) |
| 7f2 | `watch-offbody-sensor` | 三星离体检测器（`0x1101b`，"Samsung LowPower Offbody Detector"）的两处 `SensorManager.getDefaultSensor` 查找改为调用 `WatchOverrides.offBodySensor`：IHRN 的离体传感器（文件以 `"Registering BodyOffSensor listener"` 为锚点，`(IZ)` 重载）和 BP 的 `OffBodySensorImpl`（以 `"Starting OffBodySensorImpl"` 为锚点，`(I)` 重载）。手表有公开的低延迟离体检测器（类型 34）时，它返回该检测器，否则返回原本请求的传感器。每一处都是 `expect` 为 1 的 `replaceAllInFilesWithAnchor` | 框架只允许持有 `com.samsung.permission.SSENSOR` 的应用启用 `0x1101b`，所以重新签名的应用永远收不到事件（`SensorService: ... Tried enabling a sensor (Samsung LowPower Offbody Detector) without holding com.samsung.permission.SSENSOR`）。IHRN 只在「戴上」事件时创建它的调度，因此从未测量（[#26](https://github.com/LibreStatic/LibreWrist/issues/26)），BP 控制器也从未察觉手表被摘下。类型 34 报告相同的值（在体 1.0，离体 0.0），且无需权限 |
| 7g | `watch-ihrn-quiet-services` | 启动 `IhrnServiceActivity` / `BodyOffDetectServiceActivity` 的三个 `startForegroundService` 调用（「运行 ihrn 模块并创建调度器」处、`"SHWearMonitor-EnableIhrn"` 处和 `IhrnAlarmReceiver`）改为调用 `WatchOverrides.startService`，它先试 `startService`，被系统拒绝后台启动时回退到 `startForegroundService`（按服务类记忆）；两个服务的 `onCreate` 改为调用 `WatchOverrides.startForegroundIfRequired` 而不是 `startForeground`，只有回退情形下才发出通知；两个 `onCreate` 中的通道重要性常量从 4（高）改为 2（低）。每一处都是 `expect` 为 1 的 `replaceAllInFilesWithAnchor`，因此锚点一移动补丁就失败 | 这两个服务不是 UI：它们只维持 IHRN 采样存活。没有下文 `shm-watch` 的 Doze 白名单授权时，系统拒绝后台启动，回退方案保持旧行为，只是通知变为低重要性；有它时则不显示通知。真正的警报（`IhrnAlertActivity`）不受影响 |
| 7h | `watch-ihrn-alert-overlay` | manifest：添加 `<uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>`（先做一次 `expect` 为 0 的 `manifestExpect`，这样新 APK 若已声明它，补丁就失败） | 不规则心律警报（`IhrnAlertActivity`）由后台服务用 `startActivity` 打开，没有通知。厂商构建通过 `START_ACTIVITIES_FROM_BACKGROUND` 免于后台活动启动的限制，而该权限是特权的，不会授予重新签名的应用。允许 `SYSTEM_ALERT_WINDOW` app-op 后（见下文授权），应用重新获得豁免，这与桥接在手表上使用的 BAL 豁免相同 |
| 7i | `watch-apnea-quiet-service` | 启动 `ApneaMonitoringService` 的四个 `startForegroundService` 调用（WHS 睡眠助手，由 WHS 睡眠监听器和测试模拟器共用；通过 `"Sending Intent to ApneaServiceActivity: action="` 找到；`ApneaAlarmReceiver`；分析结束，`"ApneaFinishAnalyze execute"`；运行时对账，`"requestRuntimeReconcile: skip (apnea sensor permissions not granted)"`）像第 7g 行那样改为调用 `WatchOverrides.startService`；服务的前台助手（从 `onCreate` 调用；`startForeground` 调用已移出 `onCreate` 本身）改为调用 `WatchOverrides.startApneaForegroundIfRequired` 而不是 `startForeground`，它只在回退情形下发出通知，并给它配上 SHM 自己的 `apnea_sleep_apnea` 字符串（"Sleep apnea"，已翻译）作为标题，因为厂商构建的通知既无标题也无正文；`onStartCommand` 以 `WatchOverrides.ensureForegroundIfRequired` 开头（`insertAtMethodStart`，`expect` 为 1，采用 `invoke-static/range`，因为那里 `p0` 高于 `v15`），当对已在运行的服务的一次启动不得不回退为前台启动时，它用 `onCreate` 构建的通知调用 `startForeground`（此时 `onCreate` 不会再次运行）；`shealthmonitor.sleep.notification.channel` 通道的重要性从 4（高）改为 2（低）。每个启动点都是 `expect` 为 1 的 `replaceAllInFilesWithAnchor`，因此锚点一移动补丁就失败 | 该服务只对睡眠事件作出反应（入睡、醒来、当天的结束分析）：它没有 UI。它的前台通知没有正文，因此手表上每天都会出现两次「Health Monitor」，高重要性且无法清除，直到服务停止（[#13](https://github.com/LibreStatic/LibreWrist/issues/13)）。有 `shm-watch` 的 Doze 白名单授权时不显示通知；没有它时，回退方案显示低重要性的「Sleep apnea」通知。`ApneaTestDriver` 通过同一个 `startService` 发送它的 intent |
| 8 | `watch-apnea-country` | 呼吸暂停的「受支持国家」检查一开始就返回 true | 地区检查已禁用（原版是一个固定国家列表） |
| 9 | `watch-apnea-reeval-not-supported` | 在保存的呼吸暂停版本取值器中，已持久化的 `NOT_SUPPORTED` 会被重新评估而不是直接返回 | 早期构建（地区检查仍开启）持久化的值会一直卡住 |

`shm-watch` 输出还带有一个 **`globalSetting`** 授权（任何授权触及的唯一设备级设置）：把值 `Lcom/samsung/android/hardware/sensormanager/` 追加到 `hidden_api_blacklist_exemptions`。

- **它的作用**：Android ART 的隐藏 API 强制执行会遵循 `Settings.Global.hidden_api_blacklist_exemptions`，这是一个以逗号分隔的成员签名**前缀**列表；写入之后启动的进程即使这些成员在阻止列表中，也可以使用这些前缀下的成员。我们的前缀覆盖 `SemSensorManager`、`SemEcgSensorEvent`、`SemHrSensorAttribute`、`SemSensorListener` 以及该包的其余部分。
- **为什么需要**：在 Android 16 / One UI 8 Watch（Watch7/8 及更新型号，以及任何获得该框架的手表）上，这些 `com.samsung.android.hardware.sensormanager` 成员对非系统应用是 `api=blocked`。原版 SHM 是预装的系统应用，在允许列表内；我们的构建是重新签名的 `/data/app` 用户应用，因此它对那个包发起的每次调用都被拒绝，并表现为 `NoSuchMethodError`——ECG（`SemEcgSensorEvent.<init>`，也由我们的 `EcgAdapter` 构造）、BP 校准（第 7c 行）和呼吸暂停的 SpO2 探测（第 7b 行）。见 [watch-hidden-api-handoff.md](watch-hidden-api-handoff.md)（英文原文，未翻译）。
- **范围注意事项**：豁免是设备级的，对每个应用生效，针对该包前缀。它不是按应用划分的：前缀正是让它保持狭窄的原因。
- **补丁器如何应用**：它读取当前值，只有当我们的前缀还不是逗号分隔条目之一时（按条目精确比较，因此另一个形似 `sensormanager` 的条目不会被误认成我们的），才写入 `<current>,<value>`——列表未设置时则只写 `<value>`。其他工具设置的条目原样保留。该值用单引号包裹，并限制为 `^L[a-zA-Z0-9_/$-]{0,127}$`，因此无法逃出 shell 命令；若当前值的外来条目含引号或换行，则拒绝（授权失败）而不是重写。写入之后补丁器强制停止孪生应用（`am force-stop com.samsung.android.shealthmonitors`），因为 ART 在进程启动时才应用豁免列表。手表自检会读回它，并在条目中存在我们的前缀时报告为已授予。
- **还原**：补丁器的「撤销所有更改」会从列表中精确移除我们的条目（其他条目保留），并且只在没有条目剩下时才删除该设置，而不是写入空值。手动操作时，用 [installation.md](installation.zh-CN.md#2-install-order) 中的 adb 命令做同样的事。

另外还有两套注入的 smali（配置档 `inject`，在 `apktool b` 之前合并进一个新的 `smali_classesN` 目录）：`watch-mod`（`watch-mod/build-watch-mod.sh`：`EcgAdapter`、`BpAdapter`、`WatchOverrides`——`sensorAvailability`、`unregisterListener` 和 `makeHrSensorAttribute`——、`UnregisterMethod`，以及 `shminterop.hsdk` 健康追踪客户端）。

已验证 [V]，通过解码两个最终 APK 并与 `shm-watch-mod-gms-v32-signed`（已在设备上由所有者验证，把先前的包标记规范化为 `shminterop`）比较：manifest、所有打过补丁的原版 smali 以及导入的 SDK 都等价。可接受的差异：

- v32 构建仍包含 PC 中继（dex、`RelayService`、INTERNET/FGS 权限）以及 `dq1`（BT 门槛）和 `hu1.Y`（打开 URI）的调用点；这里没有。
- 日志/标识符文本已翻译：呼吸暂停日志行和 `setExactAlarmForSystemApp__...` 占位名（无行为变化）。
- `WatchOverrides` 缩减为 `sensorAvailability`。
- `EcgAdapter` 完全相同；它的三个内部类只在寄存器分配上不同（不同的 d8 构建）。
- 之前的树中引作 `Ln90$a;` / `Lxp$a;` 的两个 SDK 类（闭包成员的内部类，其重命名正则因 `$` 而漏掉）现已重命名并包含。
- SDK smali 文件中的方法顺序不同（dex 按类型名排序）。

`shm-watch` 输出还带有一个 **`deviceIdleWhitelist`** 授权（`dumpsys deviceidle whitelist +<pkg>`，理由为 `grant.why.battery_shm_watch`，在目录字符串的每个语言区域中都显示）。位于 Doze 白名单上的应用可以启动后台服务，正因如此，模式 `watch-ihrn-quiet-services` 和 `watch-apnea-quiet-service` 才能在没有前台服务通知的情况下启动 IHRN 和睡眠呼吸暂停服务。

它还带有一个 **`appop` `SYSTEM_ALERT_WINDOW` `allow`** 授权（理由 `grant.why.overlay_shm_watch`）。与模式 `watch-ihrn-alert-overlay` 一起，它让应用豁免于后台活动启动限制，因此应用处于后台时也能打开不规则心律警报界面。

## 闹钟分支版（AlarmWatch 1.3.05.5）

官方输入 `alarm-watch-1.3.05.5.apk`（`com.samsung.android.watch.alarm`），目录的配置档 `alarm`，构建脚本 `scripts/build_alarm_fork.sh` -> `$DIST_DIR/alarm-fork-1.3.05.5.apk`。该分支版通过 SHM 桥接（直接向 `LinkActivity` / `LinkReceiver` 发送 intent，签名权限 `<prefix>.shmbridge.permission.ALARM_LINK`）接收手机的闹钟，而不是通过 GMS Data Layer。与 SHM 各系列不同，这个输入是一个确切的构建，因此模式直接指名 1.3.05.5 的混淆类，且每处编辑都会断言它找到的内容（包括计数）：其他构建会中止，而不是被启发式地打补丁。`<prefix>` 即 `PKG_PREFIX`。

| # | 模式 id | 作用 |
|---|---|---|
| 1 | `alarm-verify-symbols` | `Link` 反射访问的成员都存在：`o2.b.a(String)`、`o2.c.f()`、`k0.b.a(Context)` / `c(Intent)`、`AlarmSyncService.m:J` |
| 2 | `alarm-rebrand-manifest` | Manifest 包名、动态接收器权限和两个 provider authority -> `<prefix>.shmbridge.alarm` |
| 3 | `alarm-rebrand-code` | Content URI（`u2/b`）以及 `c0/c`（3）、`J0/e`（1）、`e2/i`（2）、`Z1/b`（1）中精确的带引号包名字符串 |
| 4 | `alarm-permissions-prune` | 移除 15 个特权/系统 `uses-permission` 和 4 个厂商权限声明 |
| 5 | `alarm-notification-permissions` | 添加 `POST_NOTIFICATIONS` 和 `USE_FULL_SCREEN_INTENT` |
| 6 | `alarm-queries-libs` | 移除 `<queries>` 以及 `wear-sdk` / window / appfunctions 库；`com.google.android.wearable` 变为可选 |
| 7 | `alarm-components-prune` | 移除 16 个 GMS / 图块 / 表盘复杂功能 / 备份 / bixby / appfunctions 组件和 9 个 application meta-data 条目 |
| 8 | `alarm-provider-open` | `AlarmProvider` 去掉厂商读写权限 |
| 9 | `alarm-link-components` | 添加 `ALARM_LINK` 签名权限、`LinkActivity`（无 UI）和 `LinkReceiver`（action `<prefix>.shmbridge.alarm.IN`），两者都由该权限保护 |
| 10 | `alarm-appfunctions-drop` | 移除 `appfunctions_aggregated_deps` smali 树 |
| 11 | `alarm-semgesture-skip` | `w2/k`、`w2/j`：跳过 `sem_gesture` 查找（非系统应用不可用），`pauseGesture` 的 null 路径顺延执行；`w2/k.onStartCommand` 启动我们自己的双捏检测器（`Pinch.start`，仅在快捷操作设置开启时），`w2/j` 的离体回调把传感器值传给 `Pinch.onBody`（手腕离体时暂停检测，戴回时从全新状态恢复，与原版断开并重连手势一致），`onDestroy` 在 `super.onDestroy()` 之前停止它（锚定在那里，而不是插在方法开头，以免在已应用模式检查中与 `alarm-service-stop-on-destroy` 冲突）；manifest 声明 `uses-native-library lib_algorithm.gesture.samsung.so`（`required=false`） |
| 12 | `alarm-gms-observer-drop` | `CAlarmService.onCreate`：移除 GMS 连接观察者（它会在播放器存在之前停掉服务） |
| 13 | `alarm-service-stop-on-destroy` | `w2/k.onDestroy` 先调用 `t()`，这样声音/振动永远不会被孤立 |
| 14 | `alarm-force-sound-vibrate` | `CAlarmService.r()`：播放模式始终为 `0x11`（声音 + 振动）；音频流用途为闹钟 |
| 15 | `alarm-link-send` | `o2/b.e()`（sendMessageToAll）的方法体替换为 `Link.send(context, path, data)` |
| 16 | `alarm-hide-launcher` | 移除 `AlarmMainActivity` 的 `MAIN`/`LAUNCHER` intent-filter（该应用只为接收手机闹钟而存在；activity 本身保留） |
| 17 | `alarm-relabel` | 应用和 `AlarmMainActivity` 的标签 -> 新字符串 `interop_app_label`："Phone alarms"（默认）、"Alarmas del teléfono"（`values-es`）；厂商字符串未动 |

注入的 smali 集合（配置档 `inject`，新的 `smali_classesN` 目录）：`alarm-fork` = 来自 `shm-bridge/alarm-fork/src` 的 `Link`、`LinkActivity`、`LinkReceiver`、`Pinch` 和 `NativeWrapper`（`javac --release 11`、`d8 --min-api 34`；`scripts/lib/common.sh` 中的 `java_to_smali`）。

双捏（`alarm-semgesture-skip`）：SELinux 只让平台域和少数厂商域找到 `sem_gesture_service`，而重新签名的分支版以 `untrusted_app` 身份运行，因此够不到厂商手势管理器。`Pinch` 改为加载公开的原生库 `lib_algorithm.gesture.samsung.so`（列在 `/system/etc/public.libraries-gesture.samsung.txt` 中，因此有 `uses-native-library` 条目），向它输入线性加速度和陀螺仪采样，并在双捏时（手势 256，去抖 1.5 s）以 `QUICKACTION` 调用应用自己的 `SmartGestureEvent` 监听器；随后应用按手表上的设置稍后提醒或关闭（`setting_gesture_quick_action_alarm_alert`）。该库的 JNI 符号固定了类名 `com.samsung.android.lib_algorithm.gesture.samsung.NativeWrapper`，因此这一个自有类位于 `shminterop` 包之外（补丁器的 `DexInjection` 恰好把这个类型列入允许列表）。目录的 `minAppVersion` 是 28，因为它引用了 `Pinch` 和 `BpAdapter`（BP 传感器适配器，手表表格第 7d 行），它们只存在于 CI run 28 起构建的补丁器中；更旧的应用会构建出闹钟响铃或 BP 测量开始时崩溃的分支版。这个 run 编号只有在 run 28 确实是两个功能合入 main 之后的首个发布版时才成立：注入的 dex 随应用包分发，而不是随目录，因此从更早提交切出的发布版会让 run 28 的应用能够接受这份目录，却不携带它引用的类。若真发生这种情况，`minAppVersion` 必须改为第一个确实打包了它们的发布版的 run 编号。
已知限制：闹钟期间系统级的 `pauseGesture` 不可用；仅在 SM-R920 上端到端验证过，使用与手机同步的闹钟（Watch7/8 使用型号类型 1/2，未测试）。

已验证 [V]：解码后的结果与之前由所有者验证的分支版构建相符（规范化先前的包标记后，smali、资源和 manifest 相同）。差异：模式 16 和 17（新增）、`Link*`（日志字符串翻译为英文；d8 以相反顺序编号两个 `Link` lambda），以及签名文件。未在设备上验证。

## 三星健康 7.2.0.041

新目标（配置档 `shealth`，输入 `shealth-phone`）：完整的三星健康手机应用，**改名**为 `${PKG_PREFIX}.shealth`（标签 "Samsung Health+"）并用本地密钥重新签名，因此能装在三星签名的原版应用旁边。理由与逐功能分析：[samsung-health-survey.md](samsung-health-survey.zh-CN.md)。

```bash
scripts/build_shealth.sh                # -> $DIST_DIR/shealth-7.2.0.041-shealth.apk
SHEALTH_OOBE_LOCAL=1 scripts/build_shealth.sh   # 包含可选的 Local-only 模式
SHEALTH_CHINA_ACCOUNT_GATE=1 scripts/build_shealth.sh   # 包含实验性的中国账号模式
```

在补丁器里它和每个可选应用一样默认包含、可关闭（另一个是健康监测，`shm-phone` + `shm-watch`，共用一个开关）：「获取」步骤里的「Samsung Health+」开关控制该输入，它的模式出现在「自定义」中，输出加入手机安装。每个应用都是可选的：桥接（`bridge-phone` + `bridge-watch`）和在 Wear OS 5 上的闹钟分支版（`alarm-watch`）各有自己的开关，闹钟分支版需要桥接（见 `apps[].requires`）。

为什么是两个应用：手表上的三星健康固定了手机应用的证书（`wear-trusted-peer-packages` = `com.sec.android.app.shealth` 加三星的摘要），并静默丢弃来自其他签名者的 GMS 流量，而重新签名的手表构建又不可能（它需要 signature|privileged 传感器和健康服务权限）。因此，**原版**应用（来自 Play）保持手表连接并上传到三星云，而**打过补丁**的副本登录同一账号并从云端下载历史，在此计算手表型号白名单隐藏的手机侧功能。云端身份与签名和包名无关（调研第 1 节）。打过补丁的副本里的数据会落后一个云端同步周期（非三星手机上没有 SPP 推送）。两个应用声明同一个三星账号重定向（`sasdk://samsunghealthhybridweb/login`）：登录任一个都可能弹出应用选择器；请选发起登录的那个应用。

| # | 模式 | 作用 | 原因 |
|---|---|---|---|
| 1 | `shealth-res-webp-v72` | 重命名一个字节是 JPEG、但存储名以 `.png` 结尾的 drawable（`phr_expanded_chart_image` -> `.jpg`）；资源保留名称和 id。7.2.x 构建：7.00.x 中那三个把 WebP 存成 `.png` 的 drawable 已消失或已存为 `.webp` | 三星的流水线在存储它时未做压缩处理，aapt2 拒绝不匹配的扩展名，因此 `apktool b` 在原版树上失败；Android 按内容解码，所以改名在运行时不可见 |
| 1b | `shealth-res-webp` *（仅中国版构建 7.00.6.012）* | 第 1 行的 7.00.x 形态：重命名四个字节为 WebP/WebP/JPEG、但存储名以 `.png` 结尾的 drawable（`element_index_shape`、`coaching_jetlag_index`、`heart_health_sleep_illustration` -> `.webp`；`phr_expanded_chart_image` -> `.jpg`）；资源保留名称和 id | 原因同第 1 行 |
| 2 | `shealth-ai-provider-start` | `GenerativeAiProvider` 的设置 AI 菜单刷新（启动后台协程的无参方法，由 `ExternalSettingsProvider.onCreate` 启动）在 `ContextHolder.getContext()` 为 null 时提前返回（两个构建都是；方法名不再固定，而是按签名和方法体查找） | content provider 在 `Application.onCreate` 设置 `ContextHolder` 之前就被创建；刷新启动的协程通过 null context 访问 `SharedPreferences`，在每次冷启动时杀掉主进程（`NullPointerException`）。设置仍能拿到菜单：应用起来后，它的 `get_menu_list` 调用会启动同一次刷新 |
| 3 | `shealth-feature-dev-ui` | `FeatureManager.isEnabled()` 返回 true，且「设置 ▸ 关于」入口（`HomeSettingsAboutActivity.L1`）不再需要三星开发者模式 | 暴露应用内置的功能开关列表（`FeatureListActivity`）：约 400 个作用于 `final_feature_list_pref` 的本地开关，可在运行时编辑；没有服务器写入这些 pref |
| 4 | `shealth-vitality-tile` | `vitality_show_tile_without_capabilities` 功能开关的默认值 -> true | 否则能量分数图块及其无 HRV 数据的状态会等待手表通告 `tracker_feature.vitality_score`；有了这个开关，图块能渲染，手机侧计算（`VitalityDataGenerateWorker`）用同步来的数据供给它 |
| 5 | `shealth-rename-manifest` | `manifestRebrand` 把 `com.sec.android.app.shealth` -> `${PKG_PREFIX}.shealth`（包名、自有命名空间的权限和 authority）；11 个 `com.samsung.android.app.shealth.*` authority -> `${PKG_PREFIX}.shealth.app.*`；7 个包命名空间之外的自定义权限 -> `${PKG_PREFIX}.shealth.permission.<NAME>`（声明以及使用它们的 activity/provider 属性）；应用和启动器标签 -> "Samsung Health+"（字面量：应用引擎不加载 175 MB 的资源表） | Android 拒绝第二个用另一张证书声明同一 authority 或权限的包 |
| 6 | `shealth-rename-code` | smali：每个精确的 `"com.sec.android.app.shealth"` const-string、每个 authority 字面量（裸的和 `content://` 前缀）、OOBE 广播权限、账号类型 `com.samsung.health.auth`、应用设置 URI `package:<pkg>` 以及 `:remote` 进程名 -> 新名字 | 让代码与改名后的 manifest 保持一致（自身包名校验、content URI、同步 authority、AccountManager 类型、打开应用设置页的权限提示、远程进程检查） |
| 7 | `shealth-rename-authorities-v72` | 账号认证器和同步适配器 XML（`resXmlReplaceString`：账号类型 `com.samsung.health.auth`，4 处；同步 authority `com.sec.android.app.shealth.datastore`，2 处）-> 新名字，外加 7.2.x 在包命名空间之外的帮助文件 provider（`com.samsung.android.app.shealth.home.help.fileprovider`）：它的 manifest authority（`manifestSetAttr`）和唯一一处 `FileProvider.getUriForFile` 字面量 -> `${PKG_PREFIX}.shealth.app.home.help.fileprovider` | 只有一个包能注册某个认证器类型；同步适配器必须指向改名后的 datastore provider，否则云同步永远不会运行；否则帮助 provider 的 authority 会与原版应用的冲突 |
| 7b | `shealth-rename-account-xml` *（仅中国版构建 7.00.6.012）* | `resXmlReplaceString`：账号类型 `com.samsung.health.auth`（3 个认证器配置 + 同步适配器）和同步 authority `com.sec.android.app.shealth.datastore`（2 个同步适配器）-> 新名字 | 原因同第 7 行，只是没有帮助 provider（7.00.6.012 中不存在） |
| 8 | `shealth-samsung-account-absent` | 应用表现得仿佛三星账号应用（`com.osp.app.signin`）未安装：`DataConfig.initWithContext` 中包名字面量的 `swapConst`（供给 `SAMSUNG_ACCOUNT_CLIENT` 标志和家庭组 provider 查找）；`SamsungAccountUtils` 和 `AccountCountryLookup` 中的 `isAccountProviderSupported`、内嵌 SA SDK 的 `Util.getStandAloneApplicationInfo` / `isIotSaAppInstalled` / `isAccountSignedInFromAndroidAccountManager`、移动服务 SDK 的 `SeMobileService.isSaAgentInstalled` 和 `CommonUtils.getSupportStandAloneFromMetaData` -> false/null；在 `SHealthAccountManager.initializeHealthAccount` 中，已保存账号类型的检查（`pref_health_account_type` 等于 `com.osp.app.signin`）被强制为 false，这样在三星手机上早先运行保存的类型不会被保留 | 在三星手机上，应用把登录交给三星账号应用并使用操作系统账号类型 `com.osp.app.signin`，而它会拒绝这个改名、重新签名的副本（"a Samsung account already exists"；issue #19）。把应用当作未安装后，它改用内嵌浏览器登录和自有的认证器，与非三星手机上完全一样。在 SA 应用不存在的地方这什么也不做，所以它不是可选的。有意保留：`ea60.a` 里的版本日志以及 `setPackage` / `newChooseAccountIntent` 调用点，它们只在三星账号类型下才会到达 |
| 9 | `shealth-knox-absent` | `KnoxAdapter.isSupportedKnoxVersion()` 返回 false，于是 `isAksSakMandatory()`、`isKnoxAvailableCore()` 以及 `IcccAdapter` 中完整性检查器的选择（没有 `IcccSak`）都报告 Knox 不存在；OOBE 的 `KnoxHandlerViewModel` 于是调用 `requestKeyInitForNonSamsung`（Android 密钥库，`AksKeyRepository`）而不是 `requestKeyInitForKnox` | 在三星手机上（Android 12+、Knox API 级别 >= 20、支持 SAK），数据服务必须通过 Knox TIMA 密钥库或三星证明密钥创建其数据库密钥，而它们拒绝这个改名、重新签名的副本；首次运行设置随后以「暂时不可用」`0x2700010` 停止（`OOBE_ERROR_KNOX_INIT` = `0x27`，Knox 结果 16 = `00010`）（[#19](https://github.com/LibreStatic/LibreWrist/issues/19)）。所有 Knox 和 SAK 路径都经过 `KnoxAdapter`，而非三星密钥路径正是应用在其他手机上已经在用的那条。Knox 不存在时什么也不做 |
| 10 | `shealth-capability-gates-v72` *（可选）* | 7.2.x 构建：手表通告的服务列表检查是一个共享助手（读取 `service_capability_list` 并记录 `getServiceList: size=` 的静态方法，用于 `tracker.vitals` / `tracker.training_load` / `program.fitness_index`）-> true，按睡眠的 Vitals 设备检查（Vitals 可用性助手，`SHEALTH#VitalsAvailabilityHelper`）-> true（各一次 `setMethodBody`，`expect` 为 1） | 手表从 `model_service_capability.json` 通告它的服务列表，而该文件只把 Galaxy Watch8/Ultra 级型号列入白名单，打过补丁的副本则完全没有手表；这些功能在手机侧根据同步来的睡眠/运动历史计算。心脏健康分数、BP 趋势和听力保持关闭：它们需要一台在线连接的手表节点 |
| 10b | `shealth-capability-gates` *（可选，仅中国版构建 7.00.6.012）* | 第 10 行的 7.00.x 形态：每个内联的 `service_capability_list` 检查（`getServiceList` + `List.contains`；7.00.6.011 上 3 处：Vitals `xvx.J0`、训练负荷 `t950`、体能指数 `xao`）都被强制为 true，按睡眠的 Vitals 设备检查（7.00.6.011 上为 `xvx.K0`，历史名字；中国版构建上为 `wvo.Q`）返回 `TRUE` | 原因同第 10 行 |
| 11 | `shealth-shm-providers` | `content://com.samsung.android.shealthmonitor.sleep` 和 `.bp` URI 以及守护它们的两个 `uses-permission` 条目（`sleep.READ_SLEEP_APNEA_STATUS`、`bp.READ_MEASURE_FLAG`）-> `com.samsung.android.shealthmonitors.*` | 手机健康监测已改名（`phone-rebrand-gms`），因此 Samsung Health+ 问的是一个不存在的 provider，睡眠下也不显示睡眠呼吸暂停卡片。与健康监测侧的 `shm-provider-callers` 配对 |
| 12 | `shealth-launcher-badge` *（可选）* | `adaptiveIconBadge`：自适应图标（7.2.0.041 上 8 个（7.00.6.011 上 9 个）：应用图标加上小组件和快捷方式图标；中国版构建上 12 个，因为它保留了 3 个未使用的 `mipmap-anydpi*/ic_launcher*` 副本）在前景层右下角加上小 LibreWrist 角标，应用图标另在单色（主题）层加上 | 改名后的副本与原版应用并排安装，否则在启动器里看起来一模一样 |
| 13 | `shealth-oobe-local` *（可选，默认关闭）* | 三星账号状态取值器（7.2.0.041 中为 `j3x.s0`；7.00.6.011 中为 `j9v.s0`）报告 `LOG_IN`，因此 OOBE 之后那个强制的登录停止状态永远不会触发 | 用于在没有三星账号的情况下运行应用；首次运行向导本身没有登录步骤，这只移除它之后的门槛。默认关闭：预期重新签名的副本上云登录可用（代码里没有签名门槛）；若这台设备上登录不可用，就启用它（或在目录中把 `offByDefault` 翻转） |
| 14 | `shealth-china-account-gate` *（可选，默认关闭，实验性）* | 地区检查已禁用：在记录 `Global APK, China SACC, NO Smart Switch` 的两条登录后 OOBE 路径中（`HomeOobeWelcomeFragment` 协程和 `HomeOobeWelcomeSplashFragment`，7.2.x 上 2 处），位于 Smart Switch 恢复检查之前的账号国家检查（账号国家 == `CN`）结果被强制为 false（`insertInMethodAtMatch`，`expect` 为 2），因此应用不再以 `OOBE_GLOBAL_APK_CHINA_SACC_APP_CLOSE` 打开 `HomeAppCloseActivity`（"phone must be purchased in the country/region where your Samsung account was created"） | 国际版会为在中国大陆注册的三星账号自我关闭（[#8](https://github.com/LibreStatic/LibreWrist/issues/8)）。只触及 OOBE 调用点：账号国家检查（7.00.6.011 中为 `ozn.Y`）还有约 20 个其他调用方，用于切换中国账号功能（数量来自 7.00.6.011 的分析）。实验性：中国/国际服务器拆分由构建变体决定（7.00.6.011 中为 `fs90.u()`，在编译期固定），因此这个构建仍与国际服务器通信，CN 账号的云同步可能不可用；真正的解决办法是提供中国版输入 |

锚点：官方 APK 的语义方法名和字面量（`isEnabled()Z`、`L1()Z`、`getGroupVitality`、`vitality_show_tile_without_capabilities`），用内容选择器代替混淆名（三星账号状态取值器就是同时命名 `SamsungAccountManager$State` 的 `LOG_IN` 和 `LOG_OUT` 以及 `"getContext(...)"` 的方法；按睡眠的 Vitals 检查是记录 `SHEALTH#Vitals#AvailabilityHelper`（7.00.x；7.2.x 上为 `SHEALTH#VitalsAvailabilityHelper`）并读取 `getSleepTrackDeviceList` 的 `(SleepItem, …)Object` 方法），内联能力检查的 `getServiceList: size=` 日志字面量，drawable 名 `phr_expanded_chart_image`（中国版构建上为四个 drawable 名）以及账号状态取值器 `j3x.s0`——这个由输入哈希固定的名字（中国账号门槛改用 `Global APK, China SACC` 日志和 `SmartSwitchUtil.isRestoreAvailable` 调用作为锚点，而不是混淆名）。没有改变 id 的补丁对两个构建都适用（国际版 7.2.0.041、中国版 7.00.6.012）；第 1/1b、7/7b 和 10/10b 三对行按构建拆分，因为 7.2.x 的锚点与 7.00.x 不同（7.00.x 上的混淆名：`j9v.s0` / `q7v.n0`、`xvx.K0` / `wvo.Q`）；vitality-tile 模式也匹配它自己打过补丁的形态（`at` 之前那个可选的 `const/4`），所以应用引擎的已应用模式自检能找到它。新的三星健康版本需要重新检查锚点；引擎会失败，而不是靠猜。

中国版构建：配置档 `shealth-cn` 从输入 `shealth-phone-cn` 构建同样的 Samsung Health+（7.00.6.012，变体 `chinaFinalRelease`，来自应用宝），中国模式开启时通过输出的 `chinaFrom` 选用。它包含第 1b、2-6、7b、8、9、10b、11 和 12 行（`shealth-res-webp`、`shealth-rename-account-xml` 和 `shealth-capability-gates`；`shealth-ai-provider-start` 两个构建共用）：那个变体的账号登录本来就是可选的（所以没有 `shealth-oobe-local`），也不存在中国账号检查（所以没有 `shealth-china-account-gate`）。它与三星中国服务器通信（`*.samsunghealthcn.com`）。调研：[samsung-health-survey.md](samsung-health-survey.zh-CN.md) 第 5 节。`SHEALTH_*` 环境变量的用法相同：`scripts/build_shealth.sh shealth-cn`。

`renameFile` 只改扩展名（`<stem>.<ext>` -> `<stem>.<new ext>`）。Python 引擎在 apktool 树中重命名文件（apktool 的路径）；应用引擎通过 resources.arsc 把同样的 `res/<type>[-qual]/<name>` 解析到存储路径，发布版 APK 可能把它缩短（`res/-0_.png`），于是重命名该 zip 条目的扩展名并改写表中的路径字符串。尚未在设备上验证。

## 排除的项目及原因

- **Galaxy Wearable / heartplugin / 三星健康系列**（`wearable-*`、`hp-*`）：Galaxy Wearable 代理从未真正可用；最终设置使用原版应用。
- **PC 中继**（`phone-relay-transport`、`phone-relay-channel-stream`、`watch-relay-transport`、BT 门槛与打开 URI 覆盖、RelayService 以及 INTERNET/FGS manifest 条目）：该方案已放弃，只发布 `gms`。
- **旧的逐版本 diff**（`patches/` 针对 SHM 1.4.1.006）：已被锚定模式取代。
- **`shm-watch-apnea-country`**（旧的，已禁用，极性未验证）：由 `watch-apnea-country` 取代。
- 手表没有列出 `shm-min-age-22-to-16` 和 `generic-vendor-check`：它们在 1.5.2.009 中不匹配（列出却不匹配任何内容的模式会导致中止）。

## 尚存的疑点

- [C] `watch-mobile-installed`、`watch-apnea-reeval-not-supported` 和 `watch-alarm-system-app` 在已验证的构建里；每一个的必要性没有单独在设备上重新测试。
- [C] 旧手表构建的 INTERNET/FGS 权限只用于中继，没有重新加回；gms 方案理论上不需要它们也能工作，但这个构建没有在设备上重新跑过。
