# Hunting Horn Perfect Performance Visual Aid 1.7.2

**狩猎笛完美演奏视觉辅助** · 《怪物猎人：荒野》PC 版 · REFramework Lua

青圈从圆心向外扩大。青圈进入两条白圈之间、区域亮起时按键。脚本只读取本地猎人的状态并绘制提示，实际判定由游戏决定。

**1.7.2 补上收刀状态直接演奏的起手识别。** 从收刀状态直接按演奏时，先显示白色边界，青圈从圆心向外扩。高亮前的区间底色改为淡白色，避免青圈还没起步时先出现一整圈青色。若到演奏循环第一拍才识别到动作，白圈会临时内移，下一首恢复原有大小。个人设置不变。

## 安装和升级

1. 退出游戏。已有 REFramework 时，将安装包 `HornCue-1.7.2.zip` 解压到游戏根目录，合并 `reframework` 文件夹。
2. 使用源码包时，只需把其中的 `HornCue.lua` 复制到 `MonsterHunterWilds\reframework\autorun\`。两种安装方式选一种，覆盖旧版同名文件，只保留一个自动加载的副本。
3. 按 **Insert → Script Generated UI → Hunting Horn Perfect Performance Visual Aid**。默认英文，勾选 **Chinese** 后标题和设置项切换为中文。已有语言、位置、大小、区间和校准设置会沿用。

## 调整提示

首页提供启用、语言、恢复默认和三个预览按钮。选择 **Encore**、**Beat 2** 或 **Focus Strike** 后，拖圆心移动，拖内圈或外圈分别调整提示边界。按 **Done** 或关闭菜单结束调整。

| 折叠项 | 可调整的内容 | 默认值 |
| --- | --- | --- |
| Layout / 位置与大小 | 水平、垂直位置、大小、透明度 | 50%、64%、100%、100% |
| Encore and beats / 普通演奏与奏击 | 内圈开始、外圈结束，普通迭加和第二次奏击共用时间设置 | 60–330 ms |
| Focus Strike / 集中音击 | 音符提示开关、内外圈、扩圈微调 | 开启、0–220 ms、微调 0 ms |

内圈向内调可提早开始提示，外圈向外调可延长提示。集中扩圈微调为正时整体推迟预告。普通演奏和集中音击分别保存边界。**恢复默认**会同时重置设置与本地校准。

## 轻量版的运行方式

- 移除了诊断面板、计时统计、事件历史、完美反馈采样和导出按钮。正式脚本只写入 `reframework\data\HornCue.json`，不再生成 `HornCue-Timing.json`。旧版已经导出的文件不会被删除。
- 关闭圆环时停止游戏状态查询。未进入角色时约每 250 ms 检查一次，其他武器约每 100 ms 检查一次。使用狩猎笛时逐帧识别动作，限定在需要的阶段读取动画、库存和音符数据。
- 重用前后两帧的 Lua 表和绘图缓冲区。集中音击每次动作只需成功读取一次节奏参数和判定范围，仍逐帧读取音符进度。
- 自动校准保留。配置文件中的 `frameHints` 和 `focusMarks` 参与下一次起圈计算。卸载时删除脚本即可，删除配置文件会清除个人设置。

## 计时逻辑速查

| 现象 | 优先检查 | 相关函数 |
| --- | --- | --- |
| 收刀直接演奏时青圈一出现就很大 | 核对菜单版本为 1.7.2，检查起手类 `cWpSpOn`、`cWpMoveSpOn`、`cWpStepSpOn` 和动画库 20 的动作序列。区分青色高亮区和移动青圈。仅在循环中途加载脚本时仍可能只亮区间 | `drawStarts`、`trackSegment`、`planSwing`、`firstLoopEntry` |
| 某个方向的普通演奏漏圈或起圈太早 | 方向、动画库、动作编号序列、当前帧。未知路径第一次可能只亮区间，完成一次有效演奏后才有校准值 | `trackSegment`、`learnSegments`、`planSwing` |
| 第二次奏击不准 | 进入循环时的帧位、是否已回绕、参考拍。动画 270 可能从约 71.7 帧接入，需要先回绕再到约 34.7 帧 | `enterPhase`、`trackPhase`、`LOOP_PHASE` |
| 连续演奏漏第二首或多出一首 | 已演奏数、可用旋律、库存、动作回绕和队列上限 | `startQueue`、`observeQueue`、`continuations` |
| 集中音击停顿或漏拍 | 命中后的 `cAimHitLive`、实时音符窗口、五拍预测、当前音符序号 | `focusData`、`focus`、`prepareNotes`、`noteRings` |
| 设置页有预览但实战完全不显示 | 本地猎人、武器类型 5、武器处理对象、动作名是否被识别 | `readGame`、`actionName`、`frame` |

青圈的基准速度是每 800 ms 走过一个基准半径。进入演奏循环、触发提示和按键后出现完美反馈是三个不同的时刻。版本更新后先核对动作帧与循环接入位置，再调整预报。当前提示范围是根据历史记录估计的参考值。

## 维护者指南 · 临时恢复调试

以下内容仅供源码维护。安装包里的脚本不含采样器。**在工作目录复制一份 `HornCue.lua` 修改，保留未改动的发布版。** 游戏的 `autorun` 里始终只放一个同名副本。文件保存为 UTF-8。重载脚本或重启游戏后生效。

### 1. 加入限时采样器

在 `local function frame()` 定义的正上方插入以下代码。它最多收集 12 秒、1,000 条记录。只复制数值、布尔值与字符串，不长期持有游戏对象。请勿把 `s` 或 `progress` 直接放进历史表，这两个表会在后续帧被重用。

```lua
-- HC_DEBUG_BEGIN
local capture, captureMessage
local function sampleCue(now, s, progress, lit)
    local c = capture
    if not c or c.stopped then return end
    if now - c.start >= 12 or #c.rows >= 1000 then
        c.stopped = true
        return
    end
    if now - c.last < 0.012 then return end
    c.last = now
    local b = run
    local phase = b and b.phase
    local queue = b and b.queue
    local function rel(t)
        if t then return ms(t - c.start) end
    end
    local row = {
        tMs = rel(now), action = s and s.action or "idle",
        motion = s and s.key, frame = s and s.frame,
        endFrame = s and s.last, dir = (s and s.dir) or (b and b.dir),
        phaseFrame = phase and phase.frame,
        waitWrap = phase and phase.waitWrap,
        anchorMs = b and rel(b.anchor), growMs = b and rel(b.growAt),
        predictedMs = b and rel(b.flight),
        melody = b and b.index, note = b and b.played,
        interval = queue and queue.step, limit = queue and queue.limit,
        ring1 = progress and progress[1], ring2 = progress and progress[2],
        ring3 = progress and progress[3], lit = lit == true
    }
    if s then
        row.open, row.available = s.open, s.available
        row.count, row.stock, row.played = s.count, s.stock, s.playedCount
    end
    c.rows[#c.rows + 1] = row
end
-- HC_DEBUG_END
```

### 2. 接入每帧回调

在 `frame()` 内找到 `local progress,lit=update(s,now)`，紧接着插入以下一行，放在绘图之前。

```lua
sampleCue(now, s, progress, lit) -- HC_DEBUG
```

同一个 `frame()` 函数中，找到读取游戏状态后的 `if not s then`，在该分支中 `reset()` 之后、`return` 之前插入以下一行。这样可辨认翻滚、换武器等中断。

```lua
sampleCue(now, nil, nil, false) -- HC_DEBUG
```

### 3. 临时显示采集按钮

在 `menu()` 的主标题展开判断之后、`control("chinese",` 所在行之前插入以下代码。只有点击保存才会写文件。

```lua
-- HC_DEBUG_BEGIN
if imgui.button("Start 12s capture") then
    capture = {start=os.clock(), last=-1, rows={}}
    captureMessage = nil
end
if capture then
    imgui.same_line()
    if imgui.button("Stop and save") then
        capture.stopped = true
        local ok, result = pcall(json.dump_file, "HornCue-Debug.json",
            {version="1.7.2-dev", samples=capture.rows})
        if ok and result ~= false then
            captureMessage = "Saved to reframework/data/HornCue-Debug.json"
            capture = nil
        else
            captureMessage = "Save failed"
        end
    end
end
if capture then imgui.text("Samples  " .. #capture.rows) end
if captureMessage then imgui.text(captureMessage) end
-- HC_DEBUG_END
```

### 4. 采集与定位

1. 打开脚本菜单，点击 **Start 12s capture**，关闭菜单并执行一个动作。重新打开后点击 **Stop and save**。超过 12 秒只停止采集，仍须点击保存。重载脚本前先保存。
2. 查看 `reframework\data\HornCue-Debug.json` 的 `samples`。再次保存会覆盖同名文件，可先另存。这里采用逐帧样本格式，不能直接套用旧版事件日志解析器。
3. `tMs`、`anchorMs`、`growMs` 和 `predictedMs` 均相对采集开始计时。用 `tMs` 之差计算间隔。`frame` 是动画帧，`ring1` 至 `ring3` 为相对基准半径的比例，`lit` 表示是否高亮。缺失项意味着该阶段未读取到对应值。
4. 普通演奏按方向分组。检查第一条正半径记录是否接近零，同一个圈相邻两帧的半径增量应约等于时间差除以 800 ms。集中音击要区分不同的青圈，前一圈退出后下一圈会移到列表首位。
5. 如果所有样本都为空闲，先确认圆环已启用。再检查 REFramework 脚本加载错误。需要查看接口异常时，可在调试副本的 `frame()` 内 `if not ok then` 分支中，临时加入 `log.error(tostring(s)) -- HC_DEBUG` 并只复现一次，避免持续刷日志。

### 5. 发布前检查

- 恢复干净源码，再只移入实际修复。搜索并确认没有 `HC_DEBUG`、`sampleCue`、`HornCue-Debug.json`、`Start 12s capture` 和临时日志调用。
- 检查前后左右起手、连续三首、奏击两次、迭加、集中音击五拍、移动与打断。确认切换语言、拖动边界、重载后配置保持正常。
- 安装包内只放 `reframework/autorun/HornCue.lua`。源码包根目录只放 `HornCue.lua` 和本说明。不要打包个人设置、历史记录或调试副本。

## 验证范围

Lua 5.3、5.4 离线回放覆盖 30 至 240 FPS 下的不同方向、连续旋律、第二次奏击、后续迭加、集中音击和中断。收刀直接演奏使用模拟动作序列，检查首个青色绘制指令的半径、后续速度、首次高亮时间以及普通拔刀是否误触发。未在游戏内实测。
