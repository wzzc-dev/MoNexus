# MoChat · MoNexus 微信风 UI 实验

MoChat 是 MoNexus 仓库内的一个**实验性 UI 分支**，不是独立产品，也不是独立
仓库。它用 MoUI 重新描述 MoNexus 的信息架构，视觉语言取自微信桌面版：
灰色工具导航、会话列表、气泡时间线、通讯录与可收起的右侧详情栏。

当前只使用演示数据，尚未连接 `monexus-host`。接入 RPC 是实验的下一阶段。

实验分支：`wzzc-dev/wechat-ui`，从 `main` 拉出；不替换 `apps/desktop`。

Discover 下的工作台、任务、收件箱、机器与设置页按
`docs/wechat-adapter-baseline.md` 做 WeChat-like 组件级适配：
只对齐壳层、列表与卡片语言，不替换信息架构，也不承诺整页 1:1。

## 模块

实验代码分成三个 MoonBit 包，依赖方向固定为 `app -> ui -> core`：

| 包 | 职责 | 关键文件 |
|---|---|---|
| `core/` | 纯领域模型与 TEA 状态迁移，不依赖 MoUI | `model.mbt`、`data.mbt`、`update.mbt`、`model_test.mbt` |
| `ui/` | 微信风视图层，只读 `core` 的状态 | `imports.mbt`、`theme.mbt`、`layout.mbt`、`work_tokens.mbt`、`work_surface.mbt`、`widgets.mbt`、`chats.mbt`、`chat_detail.mbt`、`pages_common.mbt`、`contacts_page.mbt`、`team_page.mbt`、`discover_page.mbt`、`tasks_page.mbt`、`inbox_page.mbt`、`machines_page.mbt`、`me_page.mbt`、`view.mbt` |
| `app/` | MoUI `Program` 适配器与 WidgetHarness 冒烟测试 | `program.mbt`、`app_test.mbt` |

`ui/imports.mbt` 是唯一把 `core` 类型和查询函数引入 UI 包的地方；
页面文件不再各自声明导入。新增页面时只加 `ui/<feature>_page.mbt`，
需要新的领域字段时改 `core`，需要新的消息时改 `core/update.mbt`。

`core` 不引用 `@core.Point`、颜色或控件类型；`Msg::ChatScrolled` 只携带
`Double` 偏移，由 UI 在滚动回调里解包，因此领域层可以脱离 MoUI 单独测试。

## 壳层尺寸

参考窗口 1280×800，边到边布局：

- 左侧工具导航 `76pt`
- 会话 / 通讯录列表 `336pt`
- 会话头部 `64pt`
- 会话行 `68pt`
- 输入区 `158pt`
- 右侧详情栏 `300pt`，窗口宽度不小于 `1180pt` 时才显示，默认收起

浅色：`#E3E4E6` 工具导航、`#F2F2F2` 列表、`#F7F7F7` 主区、
`#0FAE6B` 整行选中绿、白色收到气泡、`#95EC69` 发出气泡。深色：
`#1E1E20` 导航、`#242426` 列表、`#19191B` 主区、`#159E68` 选中绿、
`#313133` 收到气泡、`#3EB575` 发出气泡。没有渐变、玻璃拟态或岛屿边距；
1px hairline、38–40px 圆角方形头像、6px 气泡圆角。输入工具栏位于
输入框下方，和微信 4.x 桌面版一致。

## 构建与测试

在仓库根目录：

```sh
moon build --target native apps/mochat/linux_skia
moon test  --target native apps/mochat/core apps/mochat/app
```

Linux 链接需要 Vulkan shim（`apps/mochat/linux_skia/third_party/vulkan`），
与 `apps/desktop` 相同：

```sh
LIBRARY_PATH="$PWD/apps/mochat/linux_skia/third_party/vulkan" \
  moon run apps/mochat/linux_skia --target native
```

## 截图

`MOCHAT_SCENE` 选择初始页面与主题。完整场景包含浅色与 `dark-*`：

```sh
cd apps/mochat
for scene in chats contacts team discover tasks inbox machines me \
  dark-chats dark-contacts dark-team dark-tasks dark-inbox dark-machines dark-me; do
  MOCHAT_SCENE="$scene" \
    LIBRARY_PATH="$PWD/linux_skia/third_party/vulkan" \
    ~/.moon/bin/moui screenshot --app app \
      --out "screenshots/$scene.png" \
      --width 1280 --height 800 --scale 1
done
```

批次 C 的 15 张证据、修复前后对照和几何锚点见
`docs/batch-c-evidence.md`。截图尺寸/MD5/浅暗覆盖由
`python3 scripts/audit_batch_c.py` 检查；零宽文本、水平溢出和右缘锚点
由 `moon test --target native apps/mochat/app` 中的 `batch_c_test.mbt`
断言。

支持的场景：`chats`、`contacts`、`team`、`discover`、`tasks`、`inbox`、
`machines`、`me`、`settings`，以及对应的 `dark-*`。

## 接入 `monexus-host` 的计划

1. 在 `app` 模块里加一个只读 `Projection`，字段与
   `packages/contracts` 的 Bot/Chat/Task/Team 记录对齐。
2. 用 `packages/host-client` 订阅事件，替换 `data.mbt` 的演示数据。
3. 发送消息、审批、Team Plan 等写操作走 RPC，UI 不双写状态。
4. 在 `apps/desktop` 与 `apps/mochat` 之间复用 projection，不复制契约。

## 边界

- 这是 MoNexus 仓库内的实验分支 `wzzc-dev/wechat-ui`：不是独立项目，
  不改 `apps/desktop` 的既有 224/1032 双岛设计。
- `core` 只承载 MoChat 的演示投影；正式接入时复用 `packages/contracts`
  的记录类型，不复制契约。
- 不声明为 V0.3 发布内容；`VERSION` 保持 `0.1.0`。
