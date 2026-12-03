/// Border settings are tool state, shared by ribbon and table quickbar. They
/// remain selected across cell changes and do not themselves edit the document.
library;

import '../history/history.dart' show closeHistory;
import 'controller.dart';
import 'table_ops.dart';

final _pens = Expando<OfficeTableBorderPen>('officeTableBorderPen');
OfficeTableBorderPen officeTableBorderPen(OfficeWordController controller) =>
    _pens[controller] ??= OfficeTableBorderPen(controller);

class OfficeTableBorderPen {
  OfficeTableBorderPen(this.controller);
  final OfficeWordController controller;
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
