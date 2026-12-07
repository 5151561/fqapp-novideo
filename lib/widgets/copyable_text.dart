import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// 详情页里可长按选中、由系统菜单复制的文本（#477）。
///
/// 长按弹出的是系统的选择手柄与「复制 / 全选」菜单，不是自造的提示条；
/// 复制动作、剪贴板写入和菜单文案都交给平台，输入法无障碍细节也一致。
///
/// 这里额外接管长按，是为了让默认选区就是整段：Flutter 的中文长按按单字扩展
/// 选区（实测长按书名《开局废弃宗门，我召唤了大帝长老》只选中「大」这一个字），
/// 直接用 SelectionArea 会得到“菜单弹出来了但只有一个字可复制”的结果。长按后
/// 主动调用 `selectAll(SelectionChangedCause.toolbar)` 会把整段选中并连同手柄
/// 一起显示，用户仍可拖动手柄缩小到需要的片段。
class CopyableText extends StatefulWidget {
  const CopyableText(
    this.text, {
    super.key,
    this.textKey,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.onTap,
    this.child,
  });

  final String text;

  /// 可选中区里的实际渲染体，用于内容带表情等段落（如 `CommentEmojiText`）。
  /// 为空时按 [text] 建一个普通 `Text`；非空时 [text] 只作选区文案来源，
  /// [textKey]/[style]/[maxLines]/[overflow]/[textAlign] 都不再生效。
  final Widget? child;

  /// 落在内部 `Text` 上的 key。页面与测试按它取原 `Text`（`maxLines`、样式），
  /// 所以 key 不能挂在外层包装上，否则 `tester.widget<Text>` 会拿不到。
  final Key? textKey;

  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  final TextAlign? textAlign;

  /// 点按动作（可空）。必须由本控件自己接，不能让外层按钮接：
  /// `SelectableRegion` 比外层 `InkWell`/`GestureDetector` 更深，点按会在
  /// 手势竞技场里先被选区拿走，作者行的「跳作者主页」和简介的「点按展开」
  /// 就会失效。把 onTap 放进 region 内部的识别器，点按和长按都稳定命中。
  final VoidCallback? onTap;

  @override
  State<CopyableText> createState() => _CopyableTextState();
}

class _CopyableTextState extends State<CopyableText> {
  final _areaKey = GlobalKey<SelectionAreaState>();
  final _focus = FocusNode(debugLabel: 'CopyableText');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _selectAll() {
    final area = _areaKey.currentState;
    if (area == null) return;
    // `toolbar` 这个 cause 会让选区落定后再补上手柄和菜单，本平台没有菜单时
    // 就只剩选区，不会额外弹我们自己的提示条。
    _focus.requestFocus();
    area.selectableRegion.selectAll(SelectionChangedCause.toolbar);
  }

  @override
  Widget build(BuildContext context) {
    final plain =
        widget.child ??
        Text(
          widget.text,
          key: widget.textKey,
          style: widget.style,
          maxLines: widget.maxLines,
          overflow: widget.overflow,
          textAlign: widget.textAlign,
        );
    // 空文本没有可选内容，也不该为它拦下长按。
    if (widget.child == null && widget.text.trim().isEmpty) return plain;
    final onTap = widget.onTap;
    // 读屏这一侧：长按选中是文字选择手势，不是一个「按钮」。原样把 longPress
    // 报给无障碍树，一行 18dp 高的正文会被当成一个过小的可点目标；改成自定义
    // 动作后读屏的动作菜单里仍有「选中全文」，点按动作（有的话）照常上报。
    final content = Semantics(
      onTap: onTap,
      customSemanticsActions: {
        const CustomSemanticsAction(label: '选中全文'): _selectAll,
      },
      child: GestureDetector(
        // 文本本身不参与命中测试，opaque 才能让长按落在整块文字范围内。
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        onLongPress: _selectAll,
        child: plain,
      ),
    );
    return SelectionArea(key: _areaKey, focusNode: _focus, child: content);
  }
}
