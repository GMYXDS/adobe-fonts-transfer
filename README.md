# Adobe Fonts Transfer

一个用于 Windows 的 Adobe Fonts 本地导出脚本。脚本读取 Adobe CoreSync 的字体清单，检查对应的加密及未加密缓存，并将可用字体按字体家族整理为 `.otf` 文件。

项目地址：<https://github.com/GMYXDS/adobe-fonts-transfer>

注意：本程序，仅适用于。在中  Adobe Creative Cloud 的 点击了 “单击此处安装字体以用于非Adobe用程序”的，即保存到本地，并且允许第三方应用使用的。

## 功能

- 读取 `%AppData%\Adobe\CoreSync\plugins\livetype\c\entitlements.xml`
- 从 XML 中获取字体的 `id`、`fullName` 和 `familyName`
- 支持 `properties\i18n\locales` 本地化名称，优先使用第一个 locale
- 检查加密缓存目录 `livetype\e` 中是否有对应 ID 文件
- 检查未加密缓存目录 `livetype\r` 中是否有可导出的对应 ID 文件
- 将 `r\<id>` 复制并重命名为 `<fullName>.otf`
- 有 `familyName` 时保存到 `adobe_fonts_out\<familyName>\`，否则保存到 `adobe_fonts_out\` 根目录
- 清除复制自 Adobe 缓存的隐藏和系统属性，使导出文件正常可见
- 自动处理 Windows 文件名中的非法字符、保留名称以及中文路径
- 输出每个字体的处理状态和最终统计
- 将控制台结果同步保存到 `adobe_fonts_out\adobe_fonts_transfer_result.txt`
- 处理完成后等待用户按任意键，再关闭运行窗口

隐藏属性不会影响脚本读取 `c`、`e`、`r` 目录或其中的文件。

## 系统要求

- Windows 10 或 Windows 11
- Windows PowerShell 5.1 或更高版本
- 已安装并登录 Adobe Creative Cloud
- Adobe Fonts 已同步到本机

## 使用方法

### 方法一：直接运行

双击 `adobe-fonts-transfer.cmd`。脚本会在当前工作目录下创建 `adobe_fonts_out` 文件夹；从资源管理器双击运行时，通常就是脚本所在目录。运行完成后窗口不会立即关闭，查看结果后按任意键即可退出。

### 方法二：在命令行运行

在仓库目录打开 PowerShell，然后执行：

```powershell
.\adobe-fonts-transfer.cmd
```

也可以直接运行 PowerShell 脚本：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\adobe-fonts-transfer.ps1
```

默认情况下脚本会等待按键。如果用于自动化任务、不需要等待，可以执行：

```powershell
.\adobe-fonts-transfer.cmd -NoPause
```

导出位置取决于执行命令时的当前目录。例如当前目录是 `D:\Fonts`，则输出到：

```text
D:\Fonts\adobe_fonts_out\
├── P22 Mackinac Pro\
│   └── P22 Mackinac Pro Extra Bold.otf
├── 没有字体家族信息的字体.otf
└── adobe_fonts_transfer_result.txt
```

`adobe_fonts_transfer_result.txt` 会同步记录字体的逐项处理状态、导出路径和最终统计。每次运行都会覆盖该文件，保留最新一次结果。

## 处理规则

对 XML 中的每个 `<font>`，脚本按以下顺序处理：

1. `e\<id>` 不存在：输出 `[NOT FOUND]`，表示加密缓存中不存在该字体。
2. `e\<id>` 存在、但 `r\<id>` 不存在：输出 `[ENCRYPTED ONLY]`。此时只有加密文件，无法导出，脚本会跳过。
3. `e\<id>` 和 `r\<id>` 都存在：复制 `r\<id>`，按 `fullName` 重命名并输出 `[EXPORTED]`。

各状态会补齐为相同宽度。逐字体结果只显示状态、文件 ID 和相对于 `adobe_fonts_out` 的导出位置：

```text
[EXPORTED      ] 28201 -> P22 Mackinac Pro\P22 Mackinac Pro Bold Italic.otf
[ENCRYPTED ONLY] 28202 -> Source Han Sans Bold
[NOT FOUND     ] 28203 -> Source Han Serif Regular
```

成功导出时，箭头右侧显示相对于 `adobe_fonts_out` 的文件位置；没有导出时显示 XML 中的 `fullName`，方便通过字体名称识别仅加密、缺失或失败的字体。只有 `fullName` 为空时才显示 `-`。控制台中的输出目录显示为 `.\adobe_fonts_out`，日志末尾只显示日志文件名，避免重复输出冗长的绝对路径。

脚本不会修改或移动 Adobe 原始缓存，只会复制 `r` 目录中已经存在的未加密文件。目标位置已有同名文件时会覆盖。

## XML 格式

脚本关注的结构如下，其他字段会被忽略：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<typekitSyncState>
  <fonts type="array">
    <font>
      <id>28201</id>
      <properties>
        <fullName>FZKai-Z03 Regular</fullName>
        <familyName>FZKai-Z03</familyName>
        <i18n>
          <locales type="array">
            <locale>
              <ianaTag>zh-Hans</ianaTag>
              <fullName>方正楷体_GB18030 Regular</fullName>
              <familyName>方正楷体_GB18030</familyName>
            </locale>
          </locales>
        </i18n>
      </properties>
    </font>
  </fonts>
</typekitSyncState>
```

如果 `entitlements.xml` 不存在、XML 无法解析，或者没有找到任何 `<font>` 条目，脚本会输出错误并停止。

如果字体包含 `properties/i18n/locales/locale`，脚本直接使用第一个 locale，不根据 `ianaTag` 判断语言。本地化的 `fullName` 和 `familyName` 会覆盖原名称；`locales` 为空、结构无法获取，或者第一个 locale 中某个名称字段为空时，对应字段会回退到原英文值。

## 常见问题

### 为什么提示 `ENCRYPTED ONLY`？

Adobe 的 `e` 目录中存在加密缓存，但 `r` 目录中没有对应的未加密字体。请先确认该字体已在 Adobe Creative Cloud 中启用并已完成本地同步，然后重新运行脚本。

### 为什么字体或家族名称发生了变化？

Windows 文件名不能包含 `\ / : * ? " < > |` 等字符，也不能使用 `CON`、`NUL` 等保留名称。脚本会将非法字符替换为下划线，并为保留名称添加下划线前缀。

### 脚本会处理隐藏文件吗？

会。PowerShell 可以按完整路径访问这些隐藏目录和文件，不需要先取消隐藏属性。

## 说明

本工具仅用于备份和整理当前账户已获得授权、且已由 Adobe 同步到本机的字体。请遵守 Adobe Fonts 的许可条款及字体版权要求，不要分发无权分享的字体文件。

## 参考

本项目可以平替下面2个项目，抛弃了使用otfinfo.exe读取字体信息的功能。因为xml里面已经包含了字体信息。

https://github.com/kalaschnik/adobe-fonts-revealer

https://github.com/pawalan/adobe-fonts-liberator

这个项目也不错

https://github.com/azuremxm/typerip


## 未来规划

- [ ] 在线下载WOFF2格式字体 | WOFF2 字体转换器

- [ ] Adobe 加密字体解密研究

## License

本项目使用 [MIT License](./LICENSE)。
