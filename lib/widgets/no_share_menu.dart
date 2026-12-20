// 长按菜单「去分享」工具函数。
//
// 背景：Flutter 在 Android 上会默认往长按菜单注入「分享」按钮，
// 且没有任何全局开关，只能给每个输入框 / 可选文字传 contextMenuBuilder。
//
// 用法：
//   TextField(contextMenuBuilder: noShareEditableMenu, ...)
//   SelectableText('x', contextMenuBuilder: noShareEditableMenu, ...)
//   SelectionArea(contextMenuBuilder: noShareSelectableMenu, ...)
//
// 效果：保留系统原生的复制 / 剪切 / 粘贴 / 全选，
// 只过滤掉 type == ContextMenuButtonType.share 的那一项。

import 'package:flutter/material.dart';

/// 输入框（TextField / TextFormField / SelectableText）用的过滤版菜单。
Widget noShareEditableMenu(
  BuildContext context,
  EditableTextState editableTextState,
) {
  final items = editableTextState.contextMenuButtonItems
      .where((item) => item.type != ContextMenuButtonType.share)
      .toList();
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: items,
  );
}

/// SelectionArea / SelectableRegion 用的过滤版菜单。
Widget noShareSelectableMenu(
  BuildContext context,
  SelectableRegionState selectableRegionState,
) {
  final items = selectableRegionState.contextMenuButtonItems
      .where((item) => item.type != ContextMenuButtonType.share)
      .toList();
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: selectableRegionState.contextMenuAnchors,
    buttonItems: items,
  );
}