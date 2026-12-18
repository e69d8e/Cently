# Cently（分厘）UI / UX 与无障碍审查及修复报告

> 审查日期：2026-12-17
> 审查基线：`modern-web-guidance` 现代交互、无障碍（WCAG 2.1 AA / TalkBack / VoiceOver）、表单防错、深浅色对比度与移动端触控热区规范
> 验证结果：`flutter analyze` 零告警，`flutter test` 全部 **187 项**通过（含新增 10 项 UX/无障碍/大字号回归测试及数据备份边界回归），并在 Android 模拟器 `emulator-5554` 安装运行 `app-debug.apk` 完成实机复测

---

## 一、修复总览（21 个源码文件 + 1 个回归测试文件）

### 1. 主题与全局组件（`app_theme.dart`、`numeric_keyboard.dart`、`*picker*.dart`）
- **深色模式 Switch 轨道/滑块可见性**（`lib/theme/app_theme.dart`）：补齐亮/暗两套 `switchTheme` 的 `trackOutlineColor` 与 `thumbColor`，确保深色模式下关闭态开关边框与滑块清晰可辨。
- **自定义数字键盘无障碍提示**（`lib/widgets/numeric_keyboard.dart`）：退格键补充 `Semantics(hint: '长按清空金额')`，读屏用户可感知长按清空操作。
- **日期/月份选择器热区与读屏语义**（`lib/widgets/month_picker_dialog.dart`、`lib/widgets/date_or_month_picker_sheet.dart`、`lib/widgets/record_date_time_picker_sheet.dart`）：
  - 上一月/下一月/上一年/下一年按钮补充 `tooltip`。
  - 星期栏（一至日）改为 `Semantics(label: '星期$w', excludeSemantics: true)`，避免读屏仅朗读单字。
  - 调整日历网格 `childAspectRatio`（`0.95` / `1.0` / `1.35`），并将日期/月份格与时间选择按钮统一至 ≥ 44dp 触控高度并补充完整语义标签（含「今天」「有记账」「当前时间」）。

### 2. 首页与明细列表（`lib/screens/home/home_screen.dart`）
- **手势冲突修复**：移除整页 `body` 外层的水平滑动手势监听（会与单条记录 `Dismissible` 右滑删除冲突），保留在顶部汇总卡片上左右滑动切换周期。
- **汇总卡片点击直达统计页**：为顶部本月收支结余汇总卡片补齐 `Semantics(onTap: () => MainNavigationScreen.switchToTab(context, 1))` 与提示文案。
- **顶部栏无障碍与动态提示**：「今」按钮补充 `Tooltip` 与动态语义（`回到今天` / `回到本月`）；搜索按钮 `tooltip` 随展开状态动态切换（`搜索记录` / `关闭搜索`）。
- **删除确认防误触与统一金额/回收站提示**：
  - 弹窗金额改为 `CurrencyFormat.format(record.amount)`（避免手拼 `¥` 重复或格式不统一），并明确提示「30 天内可从回收站恢复」。
  - 「取消」按钮默认 `autofocus: true`，避免外接键盘回车误删；「确认删除」按钮统一采用 `AppColors.of(context).expenseFill` / `onExpenseFill` 保证深浅色对比度。
  - 删除成功 SnackBar 统一为「已移至回收站（30 天内可在回收站恢复）」，展示时长延长至 4000ms 便于阅读。

### 3. 记账与编辑页（`lib/screens/record/add_record_screen.dart`、`edit_record_screen.dart`）
- **大字号/窄屏输入区防遮挡与键盘收起**：金额栏、名称与备注输入框在 1.6x 字体缩放与 360px 窄屏下保持清晰可读，输入框补齐 `textInputAction` 与 `onTapOutside` 收起键盘。
- **删除确认弹窗统一**：`edit_record_screen.dart` 补充回收站 30 天说明、默认聚焦「取消」与深浅色 `expenseFill`/`onExpenseFill` 按钮配色。

### 4. 统计分析页（`lib/screens/stats/stats_screen.dart`、`lib/widgets/search_filter_bar.dart`）
- **周期切换与筛选栏无障碍**：`SegmentedButton` 与筛选条件芯片统一最小 44dp 触控高度及选中状态语义，深浅色下均使用语义颜色 token。
- **图表与明细列表交互**：优化统计页与筛选栏在大字号与深色模式下的对比度和可读性。

### 5. 设置、自动续费、备份导入与分类管理（A5–A8）
- **设置页外观单选语义**（`lib/screens/settings/settings_screen.dart`）：外观模式 `ListTile` 外层包裹 `Semantics(container: true, selected: isSelected)`，实机确认 Android uiautomator 无障碍树中选中项渲染为 `selected="true"`。
- **自动续费防丢与异常兜底**（`lib/screens/settings/edit_recurring_rule_sheet.dart`、`recurring_rules_screen.dart`、`recycle_bin_screen.dart`）：
  - 编辑弹窗新增 `PopScope` 脏数据离开拦截（未修改直接关闭，修改后弹出「放弃未保存的修改？」且默认聚焦「继续编辑」）、`onTapOutside` 收起键盘、删除按钮并发防重入（`_deleting`）与 `try/catch` 兜底。
  - 分类选择芯片补充 `Semantics(button: true, selected: ...)`、44dp 最小高度与深色适配 `AppColors.categoryInk`。
  - 续费列表开关补充规则名称语义（`启用自动续费「...」`）及 `try/catch` 失败回滚提示；回收站永久删除弹窗默认聚焦「取消」并统一使用 `CurrencyFormat.format`。
- **数据备份与导入防重入及大字号防溢出**（`lib/screens/settings/data_backup_screen.dart`）：
  - 导出操作新增 `_isExporting` 防重入锁；分享接口补充 iPad 弹出锚点 `sharePositionOrigin`。
  - 导入流程新增 `PopScope(canPop: !_isImporting)` 防止导入中途返回，补齐 `try/catch/finally` 状态复位；覆盖确认框默认聚焦「取消」并统一深浅色危险按钮配色。
  - 导出操作行按钮文本采用 `FittedBox(fit: BoxFit.scaleDown)`，大字号下不溢出。
- **自动分类规则去重与去灰化**（`lib/screens/settings/edit_category_rule_sheet.dart`、`category_rules_screen.dart`）：
  - 规则编辑弹窗新增按逗号拆分的同类型关键词去重校验（避免新增被已有规则遮蔽的重复词）与删除异常兜底。
  - 规则列表移除会触发离屏渲染且降低对比度的整卡 `Opacity(0.56)`，改用浅灰/深灰弱化底色（`surfaceMuted`）表达停用态，并补齐分类徽章 `categoryInk` 与开关语义/异常回滚。
- **账单 CSV 导入与分类管理**（`lib/screens/settings/bill_import_screen.dart`、`category_manage_screen.dart`、`edit_category_dialog.dart`、`category_detail_screen.dart`）：
  - 修复 `bill_import_screen.dart` `PopScope` 在导入进行中（`_isImporting == true`）错误放行返回键的边界缺陷（`canPop: !hasLoadedBill && !_isImporting`）。
  - 修复 `_buildMiniBadge` 内部 `Row` 在 360px 窄屏 + 1.6x 字体缩放下横向溢出 58px 的真实布局缺陷（文本包裹 `Flexible`）；候选项分类芯片补充 44dp 热区与选中语义。
  - `edit_category_dialog.dart` 补充 `useSafeArea: true` 与输入框 `onTapOutside`。
  - `category_detail_screen.dart` 重命名预设弹窗改为独立 `StatefulWidget`（`_EditPresetNameDialog`）自持 `TextEditingController` 生命周期，根治退场动画期提前 `dispose` 引发的框架异常，并补齐空名/超长/同名校验；删除分类与排序交互补齐触觉反馈、默认聚焦取消与异常兜底。

---

## 二、自动化回归验证清单（`test/ux_audit_regression_widget_test.dart`）

共新增 **10 项** UX / 无障碍回归测试（另有数据备份与主流程回归，全量测试 `175 → 187`，全部通过）：
1. 数字键盘退格键暴露「长按清空金额」语义提示并支持退格。
2. 首页切月后「今」按钮带「回到本月」语义、搜索按钮 tooltip 动态切换、点击汇总卡跳转统计页。
3. 首页删除确认框默认聚焦「取消」、使用统一货币格式与 30 天回收站提示。
4. 自动续费弹窗未修改直关、修改后拦截并支持「继续编辑 / 放弃」。
5. 自动分类规则禁止新增同类型重复关键词（含逗号分隔多关键词冲突检测）。
6. 分类详情页重命名预设拦截空名、超长与同名并成功保存合法名称（验证 `TextEditingController` 无提前释放异常）。
7. 设置页外观选项暴露 `Semantics.selected` 状态。
8. **360px 窄屏 + 1.6x 大字号**在亮色与暗色模式下遍历核心 5 页零溢出。
9. 记账页在 360px + 1.6x 大字号下正常渲染交互。
10. 统计页周期切换器在深色模式下暴露选中语义。

---

## 三、Android 模拟器（`emulator-5554`）实机复测记录

- 构建 `build/app/outputs/flutter-apk/app-debug.apk` 并 `adb -s emulator-5554 install -r` 安装冷启动成功（1893ms），`flutter` / `AndroidRuntime` 日志零报错。
- 首页点击汇总卡 `(540,470)` 直接跳转到统计页，底部导航选中「统计」、统计页「支出分析 / 月度」为 `selected="true"`。
- 首页单条记录点击「删除」弹出确认框，显示 `¥1.00` 与「删除后可在 30 天内从回收站恢复」，「取消」按钮渲染为 `focused="true"`。
- 设置页外观选项无障碍树中「深色模式」外层节点 `selected="true"`。
- 自动续费页打开「添加自动续费」弹窗，输入金额 `12` 后点击右上角关闭，弹出「放弃未保存的修改？」；点击「继续编辑」回到表单、再次关闭仍弹出确认，点击「放弃」正常返回空态页。
