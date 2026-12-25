# 本地解码性能实测与优化方案

基于本机本地漫画库的只读实测（不修改、不写入、不复制原图片）。基准脚本与原始结果在 `.dart_tool/decode_bench/`（已被 `.gitignore` 忽略），本文只保留聚合数据，不包含书目名或文件路径。

> 测试口径：Windows x64、16 逻辑线程、`fvm flutter test`（flutter_tester，JIT）下调用实际 `decodeImageFile` 路径，文件已在 OS 页缓存内；不包含 GPU 上传、首帧合成与 Release AOT 差异。绝对值需在 Release 复核，阶段占比和数量级结论可直接用于决策。

## 1. 库内数据分布

| 格式 | 文件数 | 体积 | 尺寸特征 | 连续模式超预算触发缩放 |
| --- | ---: | ---: | --- | ---: |
| WebP | 71,628 | 19.16 GB | 中位 2.31 MP，最大 4.73 MP；1,360 个动画，其中 1,063 个 ≥5 MB 且全部为动画 | 0 |
| JXL | 17,440 | 4.73 GB | 中位 2.28 MP，p90 4.05 MP，最大 7.62 MP；仅 19 个含 alpha | 2,221（12.7%） |
| JPEG | 12,022 | 6.41 GB | 中位 2.39 MP，p90 4.22 MP，最大 16.0 MP；3,757 个超过 3.69 MP | 3,757（31.2%） |
| PNG | 403 | 0.75 GB | 中位 2.07 MP，最大 9.39 MP | 49（12.2%） |
| GIF | 39 | 0.25 GB | 最大 2.41 MP；全部为动画 | 0 |
| AVIF | 0 | 0 | 本地库无样本 | 0 |

- 用户当前默认模式为 gallery（`readerMode = galleryLeftToRight`，gallery 预算 12 MiB 像素），库内只有 1 张 16 MP JPEG 会触发 gallery 缩放。
- 连续/瀑布流模式的预算为 2560×1440 = 3.69 MP（极端宽高比走 8 MP）。上述超预算页全部走引擎/Dart 缩放路径。

## 2. 实测瓶颈

### 2.1 各格式完整解码耗时（gallery 预算，热缓存，ms）

| 格式 | p50 | p90 | mean | 主要耗时阶段 |
| --- | ---: | ---: | ---: | --- |
| WebP | 18.9 | 33.3 | 20.1 | 引擎 `getNextFrame`（Skia 原生解码） |
| JPEG | 29.1 | 92.2 | 41.3 | 引擎 `getNextFrame` |
| PNG | 41.2 | 51.1 | 43.2 | 引擎 `getNextFrame` |
| GIF | 5.8 | 11.2 | 6.7 | 引擎 `getNextFrame` |
| JXL（现状） | 28.0 | 45.3 | 35.9 | worker：open ~10ms + libjxl decode + raw 上传 |
| JXL（`malloc` 后） | 22.6 | 32.6 | 25.7 | open 阶段 10.1 → 0.2 ms |
| JXL（`malloc` + 16 线程） | 16.6 | 27.1 | 19.3 | decode 阶段 11.0 → 9.4 ms，worker 总耗时 -46% |

- 引擎格式的 buffer/codec glue 只有约 0.4–1.3ms / 0.2–0.6ms，`getNextFrame` 占 90% 以上；Dart 侧 `fromFilePath` 已到位，继续抠胶水代码没有收益。
- JXL 直接分阶段（p50）：read 0.5ms、open 10.1ms、decode 11.0ms、raw 2.5ms、总计 24.2ms；`calloc` 改为 `malloc` 后 open 0.2ms、总计 17.4ms；再把 worker 线程上限从 8 提到机器默认 16 后 decode 9.4ms、总计 12.5ms。
- 旧字节路径对比（热点）：direct 比 `readAsBytes + fromUint8List` 平均省 WebP 3.5ms、PNG 3.0ms、GIF 7.1ms、JPEG 1.2ms；当前 direct 路径已取得这部分收益。

### 2.2 连续模式的任意比例缩放是最大反向优化

| 格式 | 超预算样本 | 同页 gallery vs 连续 p50 | 缩放额外代价 | 问题 |
| --- | ---: | --- | ---: | --- |
| JPEG | 31/79 | 44.9 → 104.2ms | median +52ms，mean +45ms，范围 -26~+63ms | 目标比例多为 0.95/0.90，Skia 先按 8/8 全尺寸解码再做 CPU 重采样 |
| PNG | 18/88 | 39.6 → 105.2ms | median +63ms，mean +62ms，范围 +44~+73ms | PNG codec 不参与缩放解码，全尺寸解码后 CPU 重采样 |
| JXL | 20/129（库内 2,221 页） | 83.4 → 330.3ms | median +244ms，范围 +166~+433ms | Dart 面积平均缩放；库内 2,103/2,221 页仅缩小约 5–6% |
| WebP | 0/89 | 18.8ms | — | 无触发；即使强制缩小也不提速（1280×1813 全尺寸 53ms，0.5x 57ms，0.25x 52ms） |

- 全库连续模式缩放比例：JPEG 94.8% 落在 0.90–1.00；JXL 94.7% 落在 0.94–0.95。也就是说几乎都在为“极小的尺寸收益”付最贵的重采样路径。
- JPEG 实测缩放曲线（1608×2560）：全尺寸 36ms；0.95x 78ms；0.9x 73ms；0.8x 58ms；0.75x 22ms；0.67x 44ms；0.5x 14ms；0.25x 10ms。只有 libjpeg DCT 精确比例（3/4、1/2、1/4 等，即 `num/8` 且尺寸取整与 libjpeg 一致）才既缩小又加速。
- PNG 实测（2590×3623）：全尺寸 61–80ms；0.75x 137–150ms；0.5x 84–95ms；0.25x 47–57ms。缩小不减少解码工作，只增加一次全幅缩放。
- JXL：libjxl 0.13 没有可直接输出缩小终图的解码 API；当前由 Dart `_downscaleStraightRgba` 在 worker 内做面积平均，4MP 页约 150–250ms，还会阻塞单 worker 队列。

### 2.3 引擎解码并发能力与 JXL 单 worker 的差异

- 引擎格式并行解码几乎线性：3 张中等页顺序约 58–67ms，并发墙钟约 20–28ms；1/2/4 并发墙钟分别约 WebP 19/19/20ms、JPEG 15/20/25ms、PNG 25/28/26ms，6 并发开始变成两波（约 38–49ms）。即引擎线程池适合同时保持 3–4 个解码任务。
- 测试“A 启动 8ms 后启动 B”：引擎格式 B 的完成延迟约 16–24ms，与单独解码相同；JXL 单 worker 串行，B 需要等 A 剩余时间，B 延迟约 28–39ms，并发墙钟与顺序相同。
- 当前预取调度 `maxConcurrentDecodes = 1`，且滑条拖动 `_runScrubJump` 会串行等待过期目标的解码结束，再开始最新目标；快速拖动时最新目标会多等一个完整/剩余解码。引擎可并行启动最新目标，JXL 不能抢占 `readFrame()`。

### 2.4 动画帧解码与拖动争用

- 库内有 1,360 个动画 WebP（大文件 15–20MB，29–222 帧）和 39 个动画 GIF；39 个 GIF 首帧/后续帧 p50 约 2ms/1.5ms。
- 动画 WebP 首帧 p50 14.6ms、p90 45.7ms；后续帧 p50 18.3ms、p90 47.5ms、最大 49ms；帧显示间隔多为 33/42/50ms。部分页面单帧解码已超过帧间隔，会持续占满解码线程。
- `ImageStreamLifecycle` 当前接收每一帧并 `setState`。阅读动画页时、尤其拖动时旧页仍持续解码和上传；拖动预取只停了新任务，没有暂停可见页动画。

### 2.5 其余已确认的浪费点

- `_precachePage` 用 `Future.wait` 等 spread 的双图都解码完才切页；第二张慢图会推迟整页切换，引擎本可并行完成。
- JXL worker 队列没有取消/优先级；`_startDecode` 取消只移除监听，已经开始的原生解码仍运行并占住单 worker。JXL worker 60 秒空闲退出后首次再解码需重新启动（研究组估计约 7–8ms，未单独 A/B）。
- 本地封面/收藏等 `ImageProvider` 仍走 `readAsBytes + fromUint8List`，未复用 `decodeImageFile` 的 `fromFilePath`（阅读页已走；封面列表约可省 1–3ms/张，多 MB GIF 约 7ms）。
- 本地 spread 尺寸在整帧解码前未知，占位 300px 会导致布局跳变；可用 `ImmutableBuffer.fromFilePath` + `ImageDescriptor.encoded` 只读文件头拿宽高，不走整帧解码。
- 连续/瀑布流非动画 `toPage` 后预取窗口可能停在旧页（`onPositionChanged` 因页码相等提前返回）；`jumpToPage` 的同步回调可能先预热旧邻页。
- Android 阅读器会话缓存预算未生效（始终 100MB）；本机 Windows 500MB 已生效，不作本地数据结论。
- AVIF 本地 0 样本；即使将来启用，shim 单线程、多次拷贝属于远程页面优化项，本方案不占关键路径。

## 3. 优化方案

按收益/风险排序，先做 A 阶段（纯 Dart、改动小、实测收益最大），再做 B 阶段交互调度，最后 C 阶段弹性项。

### A1. 连续/瀑布流取消任意比例缩放，JPEG 改成 DCT 精确尺寸（P0）

涉及：`lib/foundation/image_provider/base_image_provider.dart`、`lib/foundation/image_provider/reader_image.dart`、`lib/pages/reader/images.dart`、`lib/foundation/image_provider/*` 相关预算测试。

- 连续模式读取预算建议统一到 gallery 的 `12 * 1024 * 1024` 像素（或新增 `continuousReaderPixelBudget` 同值；同时保留极端宽高比和单边 16384 保护）。这样本库 3,757 张 JPEG、49 张 PNG、2,221 张 JXL 全部不再触发无意义的近似缩放；库内仅 1 张 16MP JPEG 仍需缩放。
- 仍需缩放时按格式处理（在 `ReaderImageProvider.getTargetSize` 中根据本地/URL 路径扩展名分支，URL 先去掉 query）：
  - JPEG：选择满足 `ceil(w*num/8) * ceil(h*num/8) <= limit` 的最大 `num`（1..8），目标尺寸严格取 `ceil(w*num/8)`、`ceil(h*num/8)`。必须与 libjpeg 的 `jdiv_round_up` 一致，否则 Skia 仍会走 CPU 重采样。实测 7/8 并不总比全尺寸快（2480×3508：7/8 112ms vs 全尺寸 85ms），建议缩放时上限取 `num <= 6`，或对候选值做尺寸/基准选择；16MP 页用 6/8 约 157ms，优于全尺寸约 191ms。
  - PNG/WebP/GIF：缩放不减少解码耗时且增加重采样，除非超过内存上限（例如 >24–32MP 或边长相较引擎/GPU 限制），否则直接返回原尺寸；极端宽高比用 8–12MP 上限保护而不是常规缩放。
  - JXL：不在 Dart 做缩放；在合理内存上限内（本地最大 7.62MP；建议阈值至少 12–16MP）直接返回原尺寸。超过阈值再考虑方案外的原生/优化缩放，当前库不会触及。
- 内存代价：gallery 12MP 上限最大约 48MB/页，本库实际最大 9.39MP PNG ≈37.5MB，普通页约 9MB；Windows 500MB ImageCache 可容纳约 50 张普通页；需要限制同时预取数量与超大页缓存。
- 预期：连续模式每格式 p90 显著下降（JXL 251→27ms、JPEG 134→92ms、PNG 105→51ms；JXL/容器均值下降约 30–35%），gallery 仅 1 张 16MP JPEG 受影响。

### A2. JXL 解码缓冲区 `calloc` → `malloc`（P0，全模式）

涉及：`packages/jxl_native/lib/src/jxl_ffi.dart`（`JxlFrameDecoder` 的输入/输出分配及对应释放）、`test/image_codec_worker_test.dart`、`test/jxl_native_test.dart`。

- `JxlFrameDecoder` 在打开时用 `calloc` 清零整帧 RGBA 缓冲，但 libjxl 随后会写满完整帧；输入缓冲也立即被 `setAll` 覆盖。改成 `malloc`（释放改用 `malloc.free`），避免整帧零初始化；错误/提前 dispose 路径保持释放，不返回部分帧。
- 已做 A/B：worker p50 28.0→22.6ms，p90 45.3→32.6ms，mean 35.9→25.7ms；直接阶段 open 10.1→0.2ms。7.62MP 页的 open 也由约 31–52ms 级别降到平台分配开销（malloc）。
- 可选同源项：编码器 `JxlEncoderSession` 与 `decodeJxl` 的重复清零/拷贝（转码路径）可一并改，不影响本机阅读主路径。

### A3. JXL worker 线程上限 8 → 16（P0，全模式）

涉及：`packages/jxl_native/lib/src/jxl_ffi.dart` 的 `_acquireRunner`：`workers.clamp(1, 8)` 改为 `workers.clamp(1, 16)`。

- 机器逻辑线程 16，`JxlThreadParallelRunnerDefaultNumWorkerThreads()` 返回 16；当前硬裁到 8。
- 已在 `malloc` 基础上 A/B：worker p50 22.6→16.6ms、p90 32.6→27.1ms、mean 25.7→19.3ms；decode 阶段 p50 12.9→9.4ms。≤8 核设备（多数 Android）默认值不超过 8，行为不变；worker 持久存活，线程在空闲时休眠。
- 两项 JXL 修复合计：worker p50 28.0→16.6ms（-41%）、p90 45.3→27.1ms（-40%）、mean 35.9→19.3ms（-46%）。

### A4. 拖动/预取调度：最新目标优先、引擎格式允许并行（P1）

涉及：`lib/pages/reader/scaffold.dart`、`lib/pages/reader/image_prefetch.dart`、`lib/pages/reader/reader.dart`、`lib/pages/reader/images.dart`、对应 reader 测试。

- 滑条最新目标：
  - 引擎格式利用并发能力：目标变化时立即启动最新目标的解码，不必等待过期目标完成；设置较小并发上限（建议 2–4，按实测 4 是引擎甜点）并做代数校验，只有“当前最新目标且仍是当前会话”的解码结果才 `toPage`/清理旁路结果。过期解码仍会跑完（引擎无中断 API），但不能阻塞最新目标。
  - JXL/AVIF：worker 单队列无法并行/抢占，保持“最多一个在途”，新增对尚未进入 `readFrame` 的排队请求取消，避免把已跳过目标排到最新页前；可在 `_runScrubJump` 对 JXL 做短暂防抖以跳过连续快速拖动中的中间解码（需实测）。
  - spread 页：不要因为第二张图慢而阻塞第一张已好页面的显示策略若要优化需产品确认；至少让双图并行解码（`Future.wait` 已并行，缺少的是先可用后补图机制），建议保留当前“全页无黑帧”语义，优先把解码并发打通。
- 预取：
  - 引擎格式将预取解码并发从 1 提升到 2–4；JXL/AVIF 保持 1。相邻页 ±1 可在一次解码窗口内同时就绪；可评估本地 ±2 预热。
  - 快速连续翻页/fling 时丢弃尚未开始的过期预取；`_completedDecodes` 与 ImageCache 不被过期页占满。
  - 修复连续/瀑布流非动画 `toPage` 后 `onPositionChanged` 提前返回导致预取窗口停在旧页的问题；跳转目标页优先于旧邻页。
- 预期：引擎拖动落地从“过期剩余 + 最新解码”降到接近单次解码（实测并发下 B 延迟与单独解码相同，约 16–24ms）；JXL 不再被自己的排队/预取请求拖住；连续模式快速翻页不再为经过的页排队解码。

### A5. 阅读动画策略：拖动期间冻结可见页动画（P1，行为变更）

涉及：`lib/pages/reader/comic_image.dart`、`lib/components/image.dart`、`lib/pages/reader/reader.dart`、`lib/pages/reader/scaffold.dart`。

- 现状：动画 WebP/GIF 每帧都解码并触发 `setState`；大动画 WebP 单帧 18–49ms、33–50ms 一帧，解码线程常饱和；拖动时旧页动画仍继续，与目标页解码竞争。
- 最小方案：`_isScrubbingSlider` 为真时暂停/不消费可见页的后续帧（保留首帧画面），松手后恢复；或暂停期间的 `ImageStream` 并在结束后重新解析。这样可以释放解码/上传带宽给目标页。
- 可选更激进方案（需确认 UX）：大体积动画仅在点击/静止时播放，或提供阅读器动画开关；不能只改一处而忽略布局/语义测试。
- 预期：对动画 WebP/GIF 章节，消除“目标页解码等旧页帧解码”的排队；需专门跑一组大动画 WebP 页面的 A/B 实测落地延迟，当前阶段不虚报数值。

### B. 追最后 1–3ms 的次优项（P2）

1. **JXL 共享原生输出缓冲**：worker 直接解码到 UI 侧分配的 native 缓冲，传递地址而不是 `TransferableTypedData` 全帧拷贝；实测 worker 比 direct 多约 3.5ms median（p90 约 10ms），预计省 1.6–3ms/页，同时少一次 9–30MB 分配；生命周期/FFI 风险高，等 A 阶段稳定后再做。
2. **本地封面/收藏 Provider 改走 `fromFilePath`**：`LocalComicImageProvider`、`HistoryImageProvider`、`CachedImageProvider(file://)`、`ImageFavoritesProvider`、`LocalFavoriteImageProvider`；预计列表封面 1–3ms/张、GIF 约 7ms/张，主要改善书架/封面滚动。注意保持本地缺失文件、权限错误、自定义图片处理路径行为不变。
3. **本地尺寸只读文件头**：spread/占位先用 `ImmutableBuffer.fromFilePath` + `ImageDescriptor.encoded` 读取宽高，避免为测尺寸触发整帧解码及 300px 占位跳变；预计减少布局跳变而非主解码时间。
4. **JXL worker 空闲超时**：60s 退出后重启成本约 7–8ms，若长时间阅读跨 60s，可延长到会话级或按需回收；低收益低风险。
5. **AVIF**：本地 0 文件，不做；若以后在线源大量 AVIF，可另立项目加 maxThreads、原生预乘、去掉 shim 二次拷贝。

### 暂不做

- **Dart/JXL 自定义缩放 shim / SIMD**：libjxl 0.13 无终图缩放 API，需引入 Windows 原生构建链；本地库在连续模式统一预算后只有 1 张 JPEG 触达缩放，收益≈0。
- **低清预览覆盖层（此前暂缓项）**：实测表明“对原图按低分辨率重解码”对 WebP/PNG/JXL 不进反退（Skia 仍全尺寸解码；JXL Dart 缩放更慢）；只有 JPEG 的精确 DCT 缩放有收益。若后续仍想 60Hz 每帧换页，应先考虑预生成缩略图缓存/独立解码器，而不是直接重解码原始文件；当前不建议做。

## 4. 实施顺序与验收

1. **A2 + A3 + A1**：先改 JXL native 绑定分配/线程和连续预算/目标尺寸策略；跑 `fvm flutter analyze`、`image_decode_budget_test`、`image_codec_worker_test`、`jxl_native_test`、`reader_*` 相关测试；用 `.dart_tool/decode_bench` 脚本复测：
   - 连续模式 resize 触发数从 3,757/49/2,221 降到本库仅 1 张 16MP JPEG；
   - JXL worker p50 ≤ 约 17ms、p90 ≤ 约 28ms（本机 flutter_tester）；
   - JPEG 触发缩放时输出尺寸严格等于 `ceil(w*num/8) × ceil(h*num/8)`，无引擎重采样慢路径。
2. **A4**：拆分 `_precachePage`/`_runScrubJump` 为可并发的 latest-wins 任务和代数取消；预取引擎格式 2–4 并发、JXL 1；加测试覆盖快速拖动、取消、跨 spread、连续模式预取窗口；复测快速拖动的目标页落地延迟与 `reader_scrubbing_test`。
3. **A5**：确认是否接受“拖动时冻结动画”的交互变化后再改；用库内大动画 WebP 真实页做拖动落地对比。
4. **Release 复核**：`fvm flutter build windows --release` 后用真实本地漫画验证 gallery/continuous/waterfall 三种模式，重点记录：首帧时间、拖动落地时间、ImageCache 命中/淘汰、内存峰值（12MP 页 + 预取并发）、动画页 CPU；再决定是否做 B 阶段或低清预览。

## 5. 预期结果（A1–A3 完成后，基于实测分布）

| 格式 | 现状 gallery p50/p90/mean | 现状连续 p50/p90/mean | 方案后双模式 p50/p90/mean（ms） |
| --- | ---: | ---: | ---: |
| WebP | 18.9 / 33.3 / 20.1 | 18.8 / 33.4 / 20.2 | 18.9 / 33.3 / 20.1 |
| JPEG | 29.1 / 92.2 / 41.3 | 29.1 / 133.6 / 59.2 | 29.1 / 92.2 / 41.3 |
| PNG | 41.2 / 51.1 / 43.2 | 45.6 / 105.2 / 56.3 | 41.2 / 51.1 / 43.2 |
| GIF | 5.8 / 11.2 / 6.7 | 6.0 / 10.9 / 6.9 | 5.8 / 11.2 / 6.7 |
| JXL | 28.0 / 45.3 / 35.9 | 27.8 / 251.0 / 74.0 | 16.6 / 27.1 / 19.3 |

- 全库按文件数加权均值：连续模式约 34ms → 约 22.5ms（JXL/JPEG/PNG 均不再走错误缩放）；gallery 约 25ms → 约 22.5ms（JXL 页 -46%）。
- 连续模式尾部：JXL p90 251ms → 27ms，JPEG p90 134ms → 92ms，PNG p90 105ms → 51ms。
- 全分辨率单页下限仍在：WebP ~19ms、JPEG ~29ms、JXL ~17ms、PNG ~41ms 中位；拖动时引擎并发与最新目标优先可把落地从“最多 2 次解码”压回接近 1 次解码，但仍不能保证每个 16.7ms 拖动事件都换新全尺寸页；WebP 静态页的 60Hz 跟手需要预生成低清缓存，不是当前解码管线能单独突破的。

## 6. 风险与待确认

| 项 | 风险/权衡 | 处理 |
| --- | --- | --- |
| 连续预算 12MP | 大页解码内存增加（典型 +~9MB，极端 12MP 约 48MB）；500MB 缓存下可容纳页数减少 | 保留极端比例/边缘上限；预取并发按格式限制；实测内存峰值 |
| JPEG DCT 取整 | 目标尺寸与期望值有 <=12.5% 偏差；`ceil` 必须匹配 libjpeg，否则仍触发 CPU 重采样；7/8 不总是更快 | 使用 `ceil(w*num/8)`；限制 num≤6；加测试覆盖输出尺寸和时间 |
| JXL malloc | 未初始化内存依赖 libjxl 写满完整帧；异常/部分帧路径必须释放且不返回 | 只在 `FullImage`/成功帧路径返回；错误路径释放；跑 native/codec 测试 |
| JXL 16 线程 | 与 UI/其他解码争用 CPU；低端机可能反而受影响 | 仅在默认 worker 数 >8 时使用 16；Android 默认≤8 不变；复测实际帧时 |
| 拖动并发 | 过期解码浪费 CPU、可能挤占 ImageCache | 限并发 2–4；代数丢弃结果；预取与交互分开；JXL 不并发 |
| 拖动冻结动画 | 改变动画页交互；可能用户希望拖动时也播放 | 需用户确认；先只做拖动期间冻结，保留静止播放 |

## 7. 实施状态

- 已实现 A1–A3：gallery 与连续模式共用 12 MiB 预算；JPEG 命中预算时按 `ceil(边缘 × numerator / 8)` 且 `numerator <= 6` 取 DCT 目标；JXL/AVIF 与 PNG/WebP/GIF 普通页分别保留 16/24 MP 上限，极端比例和自定义更小预算仍按页预算缩放；JXL 输入/输出改用 `malloc` 并将 worker 线程上限提到 16。
- 已实现本地直接解码：普通格式走 `ImmutableBuffer.fromFilePath`，JXL/AVIF 在 worker isolate 中直接读路径；路由前读取文件头识别格式，误标扩展名或直接解码失败时回退到原字节路径。
- 已实现滑条本地预解码与拖动隔离：拖动中暂停预取、屏蔽闪白；取消拖动恢复拖动前页；异步预解码后核对章节与图片布局身份再切页。
- A4 的目标并发/抢占调度与 A5 的动画冻结尚未实施。
