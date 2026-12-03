/// Botões "Data e Hora" e "Campo" do grupo Texto da aba Inserir.
///
/// Ficam num arquivo próprio para a aba só precisar ligá-los:
///
/// ```dart
/// kit.group('Texto', [
///   kit.row([...]),
///   kit.row([buildDateTimeButton(ctx)]),
///   kit.row([buildFieldButton(ctx)]),
/// ]),
/// ```
library;

import '../../../platform/dom.dart';
import '../dialogs/date_time_dialog.dart';
import '../dialogs/field_dialog.dart';
import '../ribbon.dart';

/// "Data e Hora" — abre o diálogo de formatos ([openDateTimeDialog]).
DomElement buildDateTimeButton(RibbonContext ctx) => ctx.kit.button(
      'Data e Hora',
      'Data e Hora (inserir a data ou a hora atual, como texto ou como '
          'campo que se atualiza)',
      () => openDateTimeDialog(ctx.controller),
      extraClass: 'dq-office-btn-labeled',
      icon: 'date-time',
    );

/// "Campo" — abre o diálogo Campo ([openFieldDialog]).
DomElement buildFieldButton(RibbonContext ctx) => ctx.kit.button(
      'Campo',
      'Campo (inserir um campo: data, autor, título, número de páginas…)',
      () => openFieldDialog(ctx.controller),
      extraClass: 'dq-office-btn-labeled',
      icon: 'field',
    );
