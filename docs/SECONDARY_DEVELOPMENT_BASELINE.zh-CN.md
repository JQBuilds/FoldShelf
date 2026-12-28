# OpenShelf 二次开发前置需求：对标 Dropover

基线：OpenShelf v1.11.0（015d410，MIT，jqbuilds/dev）；本机 Dropover 5.4.1。2026-12-28 调研。Dropover 仅依据本机版本及官方公开功能说明（官网目前含 5.4.2），不反编译、不复制专有源码或品牌资源；此文是需求与静态源码对照，尚未进行端到端拖拽实测。

## 产品目标

保留 OpenShelf 的原生 Swift/AppKit、三种快捷轮盘和本地处理能力，首先成为可靠的文件/截图暂存、按顺序批量上传工具，而非追求堆叠所有 Dropover Pro 功能。官方 App 不被开发版替换；后续采用独立 bundle identifier、数据目录及测试安装包，验证后再决定发布。

## 功能矩阵

| 功能 | Dropover | OpenShelf 1.11.0 对照 | 建议 |
|---|---|---|---|
| 暂存入口 | 拖动摇晃、快捷键、菜单栏、刘海、自动化 | 按 Control 打开 Actions → Shelf；菜单栏 New Shelf；Shortcuts | P0 加可选摇晃触发、可调灵敏度及应用排除；菜单栏直接接收拖拽；保留原入口 |
| 多文件暂存 | 文件、照片、链接、文本 | 文件 URL、受支持的文件承诺（Photos、Mail、Safari）；普通 URL/文本不是 Shelf 模型的原生项 | P0 保证文件/截图批量可靠；P1 补文本、网页链接与剪贴板入口 |
| 展开/收起 | 堆叠、选择、预览及边缘停靠 | 已有折叠、网格/列表、选择、Quick Look、边缘停靠、隐藏/恢复 | P0 保持行为并回归测试，不重写已实现的功能 |
| 多 Shelf 管理 | 命名、颜色、固定、最近关闭记录 | 多个 Shelf、重启恢复、首个文件摘要；持久化模型没有自定义名称、颜色、固定标记 | P1 增加名称/颜色/固定及最近关闭恢复；持久化版本迁移 |
| 排序/批量上传 | 名称、类型、大小、添加时间排序；用户实测经历截图批量上传反序 | Shelf 维护插入数组；选择按数组过滤；监视文件夹按每批文件名排序，未明确拍摄时序语义 | **P0 截图时间升序并贯穿到接收端附件显示**；提供升降序、手动拖排与明确视觉顺序 |
| 文件处理 | 压缩、改尺寸、转格式、提取文字、PDF/ZIP | Convert/Tools 已覆盖且更丰富（OCR、背景、PDF、媒体等） | 沿用，无需重复实现；保留不覆盖原件默认策略 |
| 常用操作 | 直接操作、最近 5 项、常用目录、脚本 | Share/Copy/Move/Copy Path/Terminal，Move 记忆最近目录，轮盘搜索 | P1 添加可配置快捷操作以及常用目标目录；脚本和高级自动化后置 |
| 自动截图/监听 | 截图捕获及自动进入 Shelf、文件夹监听 | Watched Folders 与 Watch Screenshots 已实现，新文件稳定后入栏 | P0 重点优化截图顺序；保持监视目录显式选择、不重复收集处理产物 |
| 分享/云服务 | 原生共享及自有云外链、第三方云服务 | 原生 Share/AirDrop 等，无自有云外链 | 暂不开发云上传，科研数据默认本地；仅用户主动分享时传输 |
| UI/语言 | 原生视觉、多语言、细粒度设置 | 原生 SwiftUI/AppKit，当前主要英文 | P1 简洁美观、统一字号、中文/英文切换、适配明暗与 macOS 27；可选毛玻璃，不牺牲可读性 |

## P0：截图顺序问题（用户明确提出）

用户在 Dropover 将一系列截图整体上传后，发现接收端图片顺序反转。现阶段尚未定位是暂存的插入顺序、拖拽 payload、客户端上传队列还是接收端按完成时间显示，不预判根因，更不声称 OpenShelf 已存在相同错误。

1. 定义默认语义：截图按实际拍摄时间由早到晚（S1 → S2 → … → Sn）；监视到文件的时间、写入完成时间和拍摄时间分离，优先可信截图时间/元数据，文件创建时间作合理备用，遇到同一时间使用稳定序号或自然文件名作为 tie-break；不依赖文件夹枚举顺序。
2. UI 列表、网格、折叠堆叠提示及选中项导出序列共用同一稳定排序模型；提供按拍摄时间/添加时间/名称等排序、升降序和手动调整，清晰显示当前顺序。部分选择、重启、合并收集、移动/改名、转换后追加均保持可解释顺序。
3. 检查 `WatchedFolders/ArrivalTracker.swift`（当前同批 ready 以自然名排序，跨批按完成时机入栏）、`WatchedFolders/FolderMonitor.swift`、`WatchedFolders/WatchedFolders.swift`、`Shelf/Shelf.swift`（items、selectedItems 和顺序）、`Shelf/ShelfStore.swift`（持久化）、`Shelf/Views/DragSourceArea.swift`（按 items 构造 NSDraggingItem）、`DragDetection/PromisedFiles.swift`；统一输入到拖出序列，不直接盲目 reverse。
4. 接收端校验优先：使用带数字 01–10 的临时合成截图，在快慢写入交错及重复批次情况下验证 Shelf 展示与 NSDraggingItem / DataTransfer.files 的序列。再用非科研测试文件验证实际 ChatGPT、Gemini、Finder 等接收端附件排序；需要网络或外部上传前获得授权，绝不上传用户真实科研材料。若接收端按完成时间重排，记录为外部限制，并提供可选前缀序号导出或逐张有序添加方案（不自动修改原图、不自动发送）。
5. 验收：至少 10 张序号截图，快照/重启、不同速度写入、同名冲突、选中 2/4/7、手动调整、不同目标各测试；连续多轮无丢失、无重复、无反序，原文件 hash 不变。分别记录 Shelf 展示顺序、拖拽 payload 顺序和接收 UI 最终顺序。

## 迭代计划

- M1：先完善截图有序收集与批量拖出，顺便做摇晃触发/拖入入口的原型。在真实桌面以合成文件执行 QA；保留现有快捷键，在权限请求前说明用途，不新增不必要权限。
- M2：多栏组织、固定/最近、文件排序、快操作与中英语言，保留原生简约视觉。
- M3：仅按用户实际工作流补充文本、剪贴板、链接及自动化；保持无上传/无订阅。若后续公开发行，保留 MIT 版权声明、独立品牌与项目名称，再单独决策 GitHub 发布。

## 参考资料

- Dropover 官方功能：https://dropoverapp.com/
- Dropover FAQ（文件引用、免费限制、复制/移动行为）：https://dropoverapp.com/faq
- OpenShelf 官方功能：https://openshelf.space/
- OpenShelf 基线仓库：https://github.com/Manan-Santoki/OpenShelf/tree/v1.11.0
- 本地上游 `README.md`、`docs/SPEC.md`、上述 Sources 路径。
