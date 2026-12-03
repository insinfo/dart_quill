/// Border settings are tool state, shared by ribbon and table quickbar. They
/// remain selected across cell changes and do not themselves edit the document.
library;

import '../history/history.dart' show closeHistory;
import 'controller.dart';
import 'table_ops.dart';
import 'table_border_painter.dart';

final _pens = Expando<OfficeTableBorderPen>('officeTableBorderPen');
OfficeTableBorderPen officeTableBorderPen(OfficeWordController controller) =>
    _pens[controller] ??= OfficeTableBorderPen(controller);

class OfficeTableBorderPen {
  OfficeTableBorderPen(this.controller);
  final OfficeWordController controller;
  OfficeTableBorderPainter? _painter;
  bool get painting => _painter?.active ?? false;
  void setPainting(bool value) {
    (_painter ??= OfficeTableBorderPainter(controller, () => border,
            () => controller.dispatch(controller.activeView.state.tr)))
        .setActive(value);
  }

  void refresh() => _painter?.refresh();
  void dispose() => _painter?.dispose();

  String style = 'single';
  int sizeEighths = 4;
  String color = 'auto';

  Map<String, dynamic> get border => style == 'nil'
      ? {'val': 'nil'}
      : {'val': style, 'sizeEighths': sizeEighths, 'color': color};

  void apply(OfficeCellBorders edges) {
    controller.syncSelection();
    if (setCellBorders(controller.activeView.state,
        (tr) => controller.dispatch(closeHistory(tr)), edges,
        border: border)) {
      controller.dispatch(closeHistory(controller.activeView.state.tr));
    }
  }
}
