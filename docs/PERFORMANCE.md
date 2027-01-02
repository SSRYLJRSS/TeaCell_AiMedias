# 性能手册

> 更新日期：2027-01-02
>
> 修改图像、视频、列表、搜索、同步或并发代码前必须阅读本文。

## 1. 目标与基线

| 场景 | 目标或已观测基线 |
|---|---|
| JPG 320px 缩略图 | 目标 ≤5ms；历史 dev 实测约 1.9ms |
| RW2 320px | 目标 ≤100ms；历史实测约 57ms |
| RW2 1280px 高清 | 历史实测约 81ms |
| dev 全图解码 | O3 后历史实测约 0.37s，对比未优化 12.7s |
| 3 万素材网格 | 滚动无明显白块、卡顿或持续内存增长 |
| 搜索响应 | 产品目标 ≤500ms，体验目标 <300ms |
| 入库 100 图 | 立即出现占位图，主界面不冻结 |
| 打标批次 | 进度持续，网络任务不阻塞 UI |

性能数字依赖机器、样本和构建配置。记录结果时必须写明：

- 构建类型：dev/release。
- CPU、GPU、磁盘和系统。
- 文件格式、尺寸、压缩和数量。
- 是否命中缓存。
- 测试命令和原始输出。

Flutter 主线（`flutter_app/`）的性能基线按 Windows/macOS/Linux 平台分别实测，不直接沿用旧 Tauri 或 Windows-only 历史数字；打包预算与实测值以 `node scripts/a6-packaging-budget.mjs check` 读取的 `artifacts/agent-runtime/a6-03-packaging-budget.json` 为准（`artifacts/` 不入库，由本机实测生成）。未实测的平台/场景保留为空缺并写明未测，不编数字。

## 2. 图像解码

### 2.1 策略

通用解码只经 `services/imaging.rs`：

1. 尺寸探测和轻量元数据。
2. EXIF/TIFF/CR3 等内嵌预览提取。
3. JPG 不做会把主图抓回的标记扫描。
4. 占位层不做昂贵 RAW 全解码。
5. 高清层才进入 HEIC/RAW 专用解码下游。
6. 全局许可限制并发。

### 2.2 内嵌预览

相机 RAW/JPG 通常包含可快速提取的预览。关键约束：

- TIFF IFD 偏移相对 TIFF 基准，不是文件头。
- RW2 魔数为 `0x55`，Panasonic 预览可能位于 `0x2E`。
- JPEG 裁剪要容忍首尾填充字节。
- `.jpg` 禁止 FFD8 标记扫描兜底。
- 提取失败才进入兼容降级。

### 2.3 二维分箱

RAW 真解码使用 2×2 Bayer binning 生成预览级图，避免完整去马赛克的高成本。它面向缩略图，不承诺专业级显影。

### 2.4 开发构建优化

图像、RAW、颜色处理相关依赖必须在 `src-tauri/Cargo.toml` 的 dev profile 中使用合理优化级别。新增相关 crate 时同步检查：

```toml
[profile.dev.package.<crate>]
opt-level = 3
```

### 2.5 并发和锁

- 解码使用有界并发，禁止无限线程。
- DB 锁内只做短查询和写入。
- 解码、网络和大文件 IO 必须在锁外。
- 高清缩略图生成需要缓存命中和二次检查。

## 3. 视频

- 首页/网格优先使用封面或轻量预览。
- 悬浮播放必须有单实例、延迟触发和滚动抑制。
- 不兼容格式按需生成代理，不预转码整个库。
- 代理任务必须有状态、取消、清理和缓存统计。
- 视频 AI 抽帧限制帧数和分辨率，视频结果需要多帧证据合并。

## 4. 前端

| 场景 | 策略 |
|---|---|
| 素材网格 | TanStack Virtual 虚拟滚动 |
| 缩略图 | 占位图优先，高清图按需替换 |
| 入库清单 | 小列表模式不渲染重型缩略图 |
| 预览 API | 模块级缓存，重复路径不重复调用 |
| 搜索 | 输入防抖，旧响应不得覆盖新请求 |
| 查看器 | 高清/原图分层，缩放平移只改 transform |
| 任务进度 | store 聚合事件，避免页面重建全部列表 |

## 5. 搜索

- 普通搜索使用 FTS5/参数化谓词，不拉回全部 ID 再拼长 IN。
- 超级搜索列表、总数、全选和诊断共享 SearchPlanV3。
- 排序必须有稳定尾缀，避免分页重复或跳过。
- 诊断不能在每次输入时无限并发；需要 revision 丢弃旧响应。
- 大结果集的全选上限必须有明确截断和 UI 提示。
- 修改索引、SQL 或排序后必须用 3 万级数据验证。

## 6. 色彩和元数据回填

- 色板、感知哈希和媒体元数据回填必须分批、可取消、可观测。
- 批处理不得长期持数据库锁。
- 回填只更新目标字段，避免触发无关列表全量刷新。
- 大图提色应使用缩略图或采样，不读取原图全像素。

## 7. 回归检查

图像相关：

```powershell
npm run prepare-heif-libraries -- --target x86_64-pc-windows-msvc
$env:HEIF_BINARIES_DIR = (Resolve-Path "src-tauri/native/heif/x86_64-pc-windows-msvc").Path
cd src-tauri
cargo test --test format_matrix
cargo test --test perf_probe -- --ignored --nocapture
```

完整验证：

```powershell
npm run typecheck
npm run test:unit
npm run build
pwsh ./scripts/smoke.ps1
```

检查项：

- [ ] JPG 320px ≤5ms
- [ ] RW2 320px ≤100ms
- [ ] 占位层不触发 RAW 真解码
- [ ] 3 万素材滚动稳定
- [ ] 搜索目标 ≤500ms
- [ ] 入库 100 图主界面可交互
- [ ] AI/导出/代理任务不阻塞 UI
- [ ] 新增图像依赖的 dev 优化已配置

## 8. 常见反模式

1. 在数据库锁内解码、请求网络或读取大文件。
2. 引入第二套图片解码路径。
3. 把全量结果或大对象写进 React state。
4. 每次 hover 都创建播放器或并发请求原图。
5. 用未优化的 debug 配置判断库性能。
6. 为消除分页问题而无限增大 limit。
7. 在输入防抖链路中允许旧响应覆盖新响应。
8. 为了“实时”重复扫描整个媒体库。

## 10. 入库执行管线（2026-11-04）

正式入库（`services/import_execute.rs` 的 `execute_import` → `services/importer.rs` 的 `import_paths_inner`）已按“少读一遍、能并行就并行、锁外干活”收敛。改动前每个文件被整读多次，且逐条串行。

扫描/预览分类阶段（`services/importer.rs::inspect_paths_with_control`，legacy 扫描任务）也已并行：逐候选只读文件头/内嵌预览做分类，互不依赖，`par_iter` 锁外并行、结果按原顺序重排以保持计划次序；同机 release 探针 400×64×64：串行 738ms（542 项/s）→ 并行 235ms（1700 项/s），**3.14x**；真实 RAW/TIF 分类更重（读内嵌预览/尺寸探测），绝对收益更大。这直接对应最初“扫描 400+ 文件要 1 分多钟”的反馈。

- **单遍哈希+指纹**：`utils/hash.rs::sha256_full_and_plan_fingerprint_with_checkpoint` 单次顺序读，同时产出全量 `sha256` 与计划指纹（`len` 前缀 + 头 `min(len,4MiB)` + 尾 `min(len-4MiB,4MiB)` 字节），与原“全量读一遍 + 再头尾读一遍”逐字节等价。它把读取量从「全量 + 头尾」降到「全量一次」，但 CPU 哈希量不变——热页缓存下墙钟接近持平，冷存储/HDD 或网络盘上省读盘更明显；不要把它当 CPU 提速手段。
- **不重复校验已校验产物**：`stage_file_with_intent`→`resume_staged_import`→`write_verified_stage` 已在每条返回路径校验 staged 摘要等于 `expected_hash`；②a 不再对 staged 产物二次 `sha256_full`。
- **写时增量哈希**：`write_verified_stage` 边复制边累计 `Sha256`，复制结束后直接与 `expected_hash` 比对，不再重开 staged 文件整读一遍；大文件近乎省掉一半读 IO。文件对象身份与长度仍双重校验，语义与旧「重开整读比对」等价。
- **发布不重复整读**：`hard_link` 后只校验 `published_identity == staging_identity`（同一 inode），不再对发布目标 `sha256_full` 整读——staged 内容已在 `write_verified_stage` 落盘后校验过，同一文件对象再读一遍纯属浪费；大文件每次发布可省掉一整遍全量读。
- **总库根单次校验**：`execute_import` 在批次入口 `validate_library_root` 一次，`VerifiedImportExecution.root_prevalidated=true` 使 `import_paths_inner` 跳过逐条目探测文件写入。旧实现每个条目都建/写/删一个 `.bagertea-write-check-*` 探测文件（400 项即 400 次文件创建，Windows 实时防护下单次 ~20ms 量级），这是每项固定开销的一部分。
- **预校验只解析、不重复整读**：`execute_import` 重活前预校验逐条解析源（路径/授权/元数据身份）并提前收敛取消/授权错误，但**不再做头尾指纹整读**——指纹与全量 `sha256` 的比对延后到执行期的**一次整读**（`sha256_full_and_plan_fingerprint_with_checkpoint` 同时产出两者并与 `item.content_sha256` 比对）；解析出的路径存入 `resolved_sources` 供执行分支复用；执行分支后置的带指纹 `execution_source` 仍做 TOCTOU 复核。相当于每文件省去一次串行的头尾 8MiB 指纹读（400×10MB 量级可省约 3GB 串行读盘）。
- **跨条目并行**：`execute_import` 对 `included.len() >= 4` 用 rayon `par_iter` 并行跑 `execute_one_item`，小批量（<4）保持串行以省调度开销并保确定顺序；join 后按 `ordinal` 归约计数。
- **导入并发度自适应（进程级共享线程池）**：执行器持有两个**进程级共享** rayon 线程池（IO 型 / CPU 型各一个，`shared_import_pool`），多路并发导入共享这份固定预算，避免「每批各建池 × 4 路并发」把线程数相乘到 ~256（`import_batch_io_bound` 判定批次类型）。线程数在池首次创建时确定：批次平均体积 ≤2MiB 视作 IO 型（固定成本以每文件 `FlushFileBuffers` 等待为主），取 `CPU 逻辑核数 ×4`（上限 64）；平均 >2MiB 视作 CPU 哈希型，取核数（避免上下文切换）。环境变量 `TEACELL_IMPORT_THREADS` 在首次创建时覆盖（运维调优/回退）。线程栈沿用默认 2MiB（实测 512KiB 会在 debug 构建的导入路径上栈溢出）。同机连续实测（400×64×64 小图）：8 线程 17.1s / 16 线程 12.8s / 32 线程 10.6s / 48 线程 9.0s / 64 线程 8.3s，随并发单调下降且未饱和——说明小文件阶段的瓶颈是「刷盘等待的串行化」，增加并发即可重叠，而非 CPU 或哈希带宽。
- **进度回调节流 + 早期取消**：`execute_one_item` 在条目真正开始前先查一次内存标志与 `operation_cancelled`（DB），排队项可快速响应取消；进度回调对 `operation_cancelled`/`revalidate_source_authorization` 的 DB 查询按 200ms 节流（常量 `PROGRESS_DB_CHECK_INTERVAL_MS`），避免每 1MiB 事件都在单写连接上重复查询造成锁抖动；权威的取消/授权复核仍由 `checkpoint` 每块执行，语义不变。
- **进度 IPC 发射合并**：`commands/import_cmd.rs::run_import_drains` 把 `import://progress` 的向前端发射按「阶段切换 或 每 ≥100ms」合并，复制阶段每 1MiB 的细粒度事件不再逐个投递（944 文件/19GB 级约 1.8 万次 emit 可降到每秒几十次），终态 `done/failed/cancelled` 必发。合并只发生在**向外 emit 的边界**，`execute_one_item` 内部仍逐事件执行取消/授权检查，故取消与恢复语义不变。
- **单写连接串行**：DB 写入仍集中在 `import_paths_inner` ②b 的短锁批量事务（`Database` 是单写连接），解码/复制/哈希全部在锁外并行；锁内禁解码的约束不变。
- **取消与恢复语义不变**：取消在分块哈希/复制边界观测；硬错误（`PLAN_CHANGED`/授权失效）用 abort 标志让在飞项完成，`join` 后 `fail_open_items` 并结算操作，逐项收据与旧串行实现等价。

### 量化探针（`#[ignore]`，手动跑）

跑法：`cargo test --release --all-features --lib -- --test-threads=1 --ignored --nocapture perf_`。
数字依赖机器与磁盘，**未记录本机 CPU/磁盘型号**，仅用于同机改动前后对比，不作为跨机绝对值。

| 探针 | 样本 | release 实测（本机） | 说明 |
|---|---|---|---|
| `perf_large_file_import_throughput` | 24 × 10MiB（真实 JPEG + 尾随零填充，全量哈希/复制读满 10MiB） | 240MiB / 1.34s ≈ **180 MiB/s**（同机波动，另一轮 1.04s≈230 MiB/s） | 大文件走完整读路径吞吐良好；debug 仅 ≈25 MiB/s，验证“用 release 判断性能” |
| `perf_parallel_bulk_soak_400_items` | 400 × 64×64 小图 | ≈**43 项/s**（9.24s；自适应并发默认 64 线程；优化前 26 项/s/15.4s） | 小文件瓶颈是**每项固定开销**（每文件刷盘等待、逐项状态与收据写入），不是哈希带宽；并发曲线见上文「导入并发度自适应」 |
| `perf_import_paths_direct_400` | 400 × 64×64（绕过 operations 层，直接 `importer::import_paths`） | 702ms ≈ **570 项/s** | 参考下限：不经逐项 operations 记账时 importer 批处理很快 |
| `perf_operations_bookkeeping_400` | 400 项仅 register+record（无文件工作） | 51ms ≈ **0.13 ms/项** | operations 层记账本身很轻，不是瓶颈 |
| `perf_inspect_scan_400_items` | 400 × 64×64 扫描+预览分类（同进程对比） | 串行 738ms（542 项/s）→ 并行 235ms（**1700 项/s**），**3.14x** | 扫描/预览分类阶段已锁外并行；真实 RAW/TIF 分类更重，绝对收益更大 |
| `perf_parallel_bulk_soak_imports_many_items` | 48 项 | 1.94s ≈ 25 项/s | 同上量级，验证并行分支无死锁、无丢失 |
| `perf_single_pass_hash_faster_than_two_pass` | 128MiB | 两遍 1395 vs 单遍 1349 MiB/s（**0.97x**） | 单遍哈希 CPU 中性/略慢，价值只在省读盘字节，勿当 CPU 提速 |

> 绝对数字对机器负载很敏感：2026-11-04 在整机负载偏高时复跑，同一批探针（含未改动的 `perf_import_paths_direct_400` 1.12s、`perf_operations_bookkeeping_400` 0.37ms/项）整体比空闲时慢 1.7–3 倍。因此**改动前后对比必须在同一空闲状态下测**，否则会把机器噪声误判为回归；而上文「导入并发度自适应」的 8/16/32/48/64 线程曲线是在**同一进程内连续测得**，相对趋势可靠。共享池改动后再跑一次（本机非空态）：bulk400 9.79s/40.9 项/s、large 240MiB/2.07s≈116 MiB/s、direct400 979ms/409 项/s、bookkeeping 0.38ms/项——与上方区间一致，属机器噪声，不是回归。

> 真实混合集外推（2026-11-04，`F:\pictures` 944 文件/19.17GB：JPG 470×9.8MiB、RW2 465×30.6MiB、TIF 9×85.2MiB）：全链路可跑通、无死锁；磁盘复制+哈希实测 **253–310 MiB/s（F 盘写为瓶颈）**，端到端预估 **约 2–2.5 分钟（≈130–160 MB/s）**。平均 20.3MiB → 判 CPU 型取 16 线程；同盘并行复制无增益（磁盘已饱和），故大文件批次的收益来自重叠读/哈希与写盘，而非堆线程。

实验结论（分两种 fsync，勿混为一谈）：

- **SQLite 连接 fsync 不是主因**：把连接 `synchronous` 从默认（WAL 下等价 FULL）降到 `NORMAL`，400 小图仅约 **12%** 变化；不必为此改数据库耐久性契约。
- **每文件落盘刷盘成本很高**：`write_verified_stage` 内的 `destination.sync_all()`（Windows `FlushFileBuffers`）在本机单次约 **58ms**；测试中临时跳过时串行 400 小图 33.5s→10.3s（约 3 倍）。生产保留 `sync_all` 以满足「崩溃后收据与字节一致」的耐久性契约，靠**跨条目并行**把它与其它条目的复制/哈希重叠（400 小图由 14.0s 降到约 9–10s，其中把 IO 型批次并发提到核数×4、上限 64 贡献了主要下降）。若将来要再压，方向是「批量/分组提交后再统一刷盘」或按用户配置放宽耐久性，而不是删掉单文件刷盘。
- **下一步**：继续降低「每项 DB 往返与语句准备」与暂存/发布路径的固定开销（已去掉逐项探测文件、staged 重开整读、发布目标重复整读）。

业界同类做法（供后续演进参考）：Immich 在上传时即算 SHA1 做内容去重、把缩略图/元数据放后台任务；PhotoPrism 对“同内容”串行、对不同文件并行索引；SQLite 单写库用 WAL + 批量事务可获得数倍写入提升。任何“为校验而重复整读同一文件”或“在 DB 锁内哈希/解码/复制”的写法都应视为反模式。

**已知取舍（重要，勿当 bug 误报）**：

- **计划指纹只覆盖头 4MiB + 尾 4MiB + 长度**（`utils/hash.rs` 的 `PLAN_FINGERPRINT_SAMPLE_BYTES`）。这对“快速扫描 + 防误绑”足够，但 **>8MiB 文件若中段被篡改且大小/mtime/文件身份都不变**，指纹发现不了，会按其当前字节导入。要整文件绑定就得在准备阶段全量哈希，会显著拖慢扫描——这是速度与强度的显式取舍，不是本次引入的缺陷。
- **预校验不再提前整批拒绝内容变更**：预校验只解析路径/授权/元数据身份，字节一致性改由执行期整读一次性校验。因此大批量时，某个文件的内容变更可能在若干其它条目已入库后才被发现（操作最终 `Failed`/`PartiallySucceeded`，逐项收据准确，**不会发布错误字节**）。旧串行预校验能“整批先拒”，本改动为省串行读盘放弃了该原子性。
- **执行期每文件整读两次的取舍**：执行期先 `sha256_full_and_plan_fingerprint_with_checkpoint` 整读一次产出 full sha256 + 计划指纹，`write_verified_stage` 复制时再增量哈希一次（校验写入字节）。理论上可合并成「复制时单遍哈希」，省一次全量读（19GB 级约省数十秒），但会失去「复制前用完整 sha256 预查重（`existing_asset_for` 命中即跳过复制）」和「复制前与计划指纹整文件比对」的早期拒绝——需重新定义重复检测时机，属产品语义变更，暂不落地；如后续要极端吞吐可再评审。
- **同盘并行复制无增益**：目标库与源同盘时磁盘写已饱和，堆线程不提升吞吐；并发收益主要来自重叠每文件 `sync_all` 等待与读/算混合，跨盘或小文件批处理收益更明显。

## 9. 2.0 Agent Windows工程预算（已独立复核）

2026-10-09，用户授权的独立复核者 `/root/review_agent_runtime` 批准以下 Windows x64 工程预算及检查条件。该批准固定后续实现的上限，不代表当前最终制品、所有A0任务或发布已通过；实际状态和原始测量证据只见[PROJECT_PLAN第9节](PROJECT_PLAN.md#9-20-agent开发状态)。目标平台支持等级沿用[PLATFORM](PLATFORM.md)，Mac/Linux须分别建立本机基线并取得复核，不沿用Windows验收结果。

| 项目 | 批准上限 | 检查条件及理由 |
|---|---|---|
| Windows x64 NSIS增量 | 增量≤50MiB，且“安装包增量÷无Agent基线包体”≤160%，两项均满足 | 用同配置实际安装包字节数和 SHA-256 核算；百分比明确以无Agent基线包体为分母。依据原型制品测量保留实现余量，仍要求处理不必要资产；A3/A6按最终配置重测 |
| Agent附加运行时解包总量 | ≤250MiB | 单目标实际随包文件总量，含Node/Pi/原生模块/许可；不把压缩包大小当解包大小，不把源node_modules总量当最终安装量 |
| Windows Host新进程SDK ready | 每次≤5秒 | 固定随包Node、无系统Node、无真实模型，至少10次独立进程并保留原始样本；不含模型首token，不能称磁盘冷缓存测量 |
| 正常退出 | 每次≤1秒 | 仅空闲或已停止推理的Host正常退出；业务任务中断另验证状态/收据，不以强杀满足正常退出指标 |
| Node Host空闲working set | ≤192MiB | SDK初始化后、单Host、无模型请求；实际部署需扣除测量器/fixture，同条件重复采样 |
| Node Host单流working set与进程峰值 | ≤256MiB | 短文本、340KB Unicode、1.8MB文本请求各至少10次；数据含请求构造/上传与结果消费；多会话切换及压缩另回归 |
| 独立Rust网关增量working set | ≤32MiB | 仅适用于当前debug独立原型比较；生产网关进入主Rust进程后须重新定义相同基线的主进程增量，不能直接复用进程总量 |

这些上限是已批准的Windows工程门禁，不是硬内存沙箱或收费限额。当前网关每个profile已有10次连续请求、生命周期有10次新进程样本，准确结果见项目计划；它们没有干净机器、磁盘冷缓存、最终GUI或其他平台证明。网关样本共用一个Node进程，fixture/采样器仍影响负载；安装包实测对应较早的资源overlay，也没有冒充当前完整代码包。新代码、大批量媒体与生产GUI可能增加资源，须在A3/A6按最终制品重测。

独立复核已确认以下工程代价：完整Pi/Node会增加安装体积和常驻内存；保持一个宿主并按需启动，不能通过移除授权/恢复能力来压预算。若后续任一指标超限，先定位重复依赖、未用原生资产与上下文投影，不静默调整阈值；更改由同一架构/发布复核角色明确批准。其他平台在其本机建立相应基线，Windows数字不作为已获批准的Mac/Linux预算。
