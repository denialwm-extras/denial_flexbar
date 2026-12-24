// SPDX-License-Identifier: GPL-3.0-only
/// The apps or the processes: the tools, the table, what is said about the
/// chosen ones, and the details. SPEC 23.4 to 23.7.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../modules/button.dart' show motion;
import '../popups/parts.dart';
import '../smooth.dart';
import 'columns.dart';
import 'details.dart';
import 'ending.dart';
import 'manager.dart';
import 'menus.dart';
import 'model.dart';
import 'numbers.dart';
import 'parts.dart';
import 'rows.dart';
import 'table.dart';
import 'window.dart';
import 'worker.dart';

class TablePage extends ConsumerStatefulWidget {
  const TablePage({super.key, required this.window, required this.page});
  final TaskWindowState window;

  /// It keeps its own while another page comes in front of it.
  final TaskPage page;

  @override
  ConsumerState<TablePage> createState() => _TablePageState();
}

class _TablePageState extends ConsumerState<TablePage> {
  final _scroll = ScrollController();
  final _list = GlobalKey();

  TaskWindowState get window => widget.window;
  bool get _apps => widget.page != TaskPage.processes;
  bool get _mini => widget.page == TaskPage.overview;
  double get _height => _mini
      ? 38
      : _apps
      ? 42
      : 36;

  /// What shows now, in its order.
  List<TaskRow> _rows = const [];
  List<Object> get _keys => [for (final row in _rows) row.key];

  /// While the mouse is over the list nothing changes its place.
  bool _over = false;
  Object? _heldFor;
  Map<Object, int>? _held;

  /// While the mouse pulls the side of a column.
  TaskColumns? _sizing;

  late final _option = _apps ? appColumnsOption : processColumnsOption;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<TaskRow> _find(TaskColumns columns, {required bool tree}) {
    final search = window.search.text;
    final what = (search, columns.sort, columns.down, tree, window.whose);
    final order = rowOrder(columns, _over && what == _heldFor ? _held : null);
    final feed = window.feed;
    final processes = _apps
        ? null
        : [
            for (final proc in feed.processes ?? const <Proc>[])
              if (window.whose.has(proc)) proc,
          ];
    final rows = processes == null
        ? findRows(feed.appList, search, order)
        : tree
        ? treeRows(processes, search, window.closedRows, order)
        : findRows(
            [for (final proc in processes) TaskRow.of(proc)],
            search,
            order,
          );
    _heldFor = what;
    _held = {for (final (i, row) in rows.indexed) row.key: i};
    return rows;
  }

  List<TaskRow> get _chosen => [
    for (final row in _rows)
      if (window.picks.has(row.key)) row,
  ];

  void _save(TaskColumns next) => _option.save(ref, next.saved);

  void _end(Signal signal) => window.end(_chosen, signal);

  void _tap(TaskRow row) {
    window.listFocus.requestFocus();
    final picks = window.picks;
    if (shiftIsDown) {
      picks.reach(row.key, _keys);
    } else if (controlIsDown) {
      picks.toggle(row.key);
    } else {
      picks.only(row.key);
    }
  }

  void _rowMenu(BuildContext from, TaskRow row, Offset? point) {
    window.listFocus.requestFocus();
    if (!window.picks.has(row.key)) window.picks.only(row.key);
    final rows = _chosen;
    window.openMenu(
      from,
      width: 230,
      point: point,
      builder: (_) => RowMenu(window: window, rows: rows),
    );
  }

  void _configure() {
    // From the menu that is open, which it takes the place of.
    window.openMenu(
      _tools.currentContext!,
      width: 340,
      builder: (_) => ColumnsMenu(option: _option, window: window),
    );
  }

  final _tools = GlobalKey();

  void _fold(TaskRow row, {required bool open}) => setState(() {
    open ? window.closedRows.remove(row.key) : window.closedRows.add(row.key);
  });

  void _show() {
    final at = _rows.indexWhere((row) => row.key == window.picks.cursor);
    if (at < 0 || !_scroll.hasClients) return;
    final place = _scroll.position;
    final top = at * _height, bottom = top + _height;
    if (top < place.pixels) {
      place.jumpTo(top);
    } else if (bottom > place.pixels + place.viewportDimension) {
      place.jumpTo(
        (bottom - place.viewportDimension).clamp(0, place.maxScrollExtent),
      );
    }
  }

  void _step(int by, {bool reach = false}) {
    window.picks.move(by, _keys, reach: reach);
    _show();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final shift = keyboard.isShiftPressed, control = keyboard.isControlPressed;
    final other = keyboard.isAltPressed || keyboard.isMetaPressed;
    if (other) return KeyEventResult.ignored;
    final picks = window.picks;
    final at = _rows.where((row) => row.key == picks.cursor).firstOrNull;
    final page = _scroll.hasClients
        ? (_scroll.position.viewportDimension / _height).floor()
        : 10;
    final first = event is KeyDownEvent;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _step(1, reach: shift);
      case LogicalKeyboardKey.arrowUp:
        _step(-1, reach: shift);
      case LogicalKeyboardKey.pageDown:
        _step(page, reach: shift);
      case LogicalKeyboardKey.pageUp:
        _step(-page, reach: shift);
      case LogicalKeyboardKey.home:
        _step(-_rows.length, reach: shift);
      case LogicalKeyboardKey.end:
        _step(_rows.length, reach: shift);
      case LogicalKeyboardKey.arrowRight:
        if (at?.open == null) return KeyEventResult.ignored;
        at!.open! ? _step(1) : _fold(at, open: true);
      case LogicalKeyboardKey.arrowLeft:
        if (at?.open ?? false) {
          _fold(at!, open: false);
        } else {
          final parent = at == null
              ? null
              : _rows
                    .where((row) => row.proc.pid == at.proc.parent)
                    .firstOrNull;
          if (parent == null || _apps) return KeyEventResult.ignored;
          picks.only(parent.key);
          _show();
        }
      case LogicalKeyboardKey.space:
        if (first && at != null) {
          control ? picks.toggle(at.key) : picks.only(at.key);
        }
      case LogicalKeyboardKey.keyA when control:
        picks.everything(_keys);
      case LogicalKeyboardKey.delete:
        // Held down, it would answer for the person.
        if (first) _end(shift ? Signal.force : Signal.end);
      case LogicalKeyboardKey.contextMenu:
        if (first) _keyMenu(at);
      case LogicalKeyboardKey.f10 when shift:
        if (first) _keyMenu(at);
      default:
        final text = event.character;
        if (control ||
            text == null ||
            text.isEmpty ||
            text.codeUnitAt(0) < 33) {
          return KeyEventResult.ignored;
        }
        window.search.text += text;
        window.search.selection = TextSelection.collapsed(
          offset: window.search.text.length,
        );
        window.searchFocus.requestFocus();
    }
    return KeyEventResult.handled;
  }

  void _keyMenu(TaskRow? at) {
    if (at == null) return;
    final list = _list.currentContext!;
    final box = list.findRenderObject()! as RenderBox;
    final y = (_rows.indexOf(at) + 1) * _height - _scroll.position.pixels;
    _rowMenu(
      list,
      at,
      box.localToGlobal(Offset(40, y.clamp(0, box.size.height))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(shellSettingsProvider.select(_option.read));
    final tree =
        !_apps && ref.watch(shellSettingsProvider.select(treeOption.read));
    final columns = _sizing ?? TaskColumns.of(saved);
    return ListenableBuilder(
      listenable: Listenable.merge([window.feed, window.search]),
      builder: (context, _) {
        _rows = _find(columns, tree: tree);
        final beside = window.details && widget.page == TaskPage.apps;
        final cover = beside && window.cover;
        final picks = _apps ? window.appPicks : window.processPicks;
        final details = beside
            ? ListenableBuilder(
                listenable: picks,
                builder: (context, _) => AppDetails(
                  window: window,
                  row: window.feed.appList
                      .where(
                        (row) => row.key == picks.cursor && picks.has(row.key),
                      )
                      .firstOrNull,
                ),
              )
            : null;
        if (cover) return details!;
        final main = ListenableBuilder(
          listenable: Listenable.merge([picks, window.ending]),
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _toolbar(context, tree: tree),
              const SizedBox(height: 8),
              Expanded(child: _table(columns)),
              if (!_mini) ...[const SizedBox(height: 8), _status(context)],
            ],
          ),
        );
        return details == null
            ? main
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: main),
                  const SizedBox(width: 12),
                  SizedBox(width: 300, child: details),
                ],
              );
      },
    );
  }

  // The tools.

  Widget _toolbar(BuildContext context, {required bool tree}) {
    final look = PopupLook.of(context), tight = window.tight;
    final can = _chosen.any((row) => row.canEnd);
    final end = _apps ? 'Quit app' : 'End process';
    return SizedBox(
      key: _tools,
      height: 36,
      child: Row(
        children: [
          if (_mini) ...[
            const SizedBox(width: 4),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Applications',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: look.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
          SizedBox(
            width: tight
                ? 150
                : _mini
                ? 200
                : 230,
            child: _Search(
              window: window,
              onDown: () {
                window.listFocus.requestFocus();
                _step(1);
              },
            ),
          ),
          if (!_mini) const Spacer(),
          ToolButton(
            Icons.stop_circle_outlined,
            end,
            text: tight ? null : end,
            onTap: can ? () => _end(Signal.end) : null,
          ),
          if (_apps)
            ToolButton(
              Icons.view_sidebar_outlined,
              'Details',
              on: window.details && !_mini,
              onTap: () => window.showDetails(on: _mini || !window.details),
            )
          else ...[
            ToolButton(
              Icons.format_list_bulleted_rounded,
              'List',
              on: !tree,
              onTap: () => treeOption.save(ref, false),
            ),
            ToolButton(
              Icons.account_tree_outlined,
              'Tree',
              on: tree,
              onTap: () => treeOption.save(ref, true),
            ),
            Builder(
              builder: (context) => ToolButton(
                Icons.person_outline_rounded,
                'Show: ${window.whose.long}',
                text: tight ? null : window.whose.label,
                end: Icons.expand_more_rounded,
                onTap: () => window.openMenu(
                  context,
                  width: 220,
                  builder: (_) => WhoseMenu(window),
                ),
              ),
            ),
          ],
          Builder(
            builder: (context) => ToolButton(
              Icons.more_horiz_rounded,
              'More',
              onTap: () => window.openMenu(
                context,
                width: 260,
                builder: (_) => MoreMenu(
                  option: _option,
                  window: window,
                  onConfigure: _configure,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // The table.

  Widget _table(TaskColumns columns) {
    final look = PopupLook.of(context), feed = window.feed;
    final answer = window.ending.answer;
    return TaskCard(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final letters = MediaQuery.textScalerOf(context).scale(12) / 12;
          final fitted = fitColumns(
            columns,
            constraints.maxWidth,
            hideDisk:
                window.slim || window.details && widget.page == TaskPage.apps,
            gpu: feed.tellsGpu,
            letters: letters,
          );
          final countIt =
              window.area >= 700 * max(1, letters) &&
              !(window.details && !_mini);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TableHead(
                columns: columns,
                fitted: fitted,
                onChange: _save,
                onSize: (next) => setState(() => _sizing = next),
                onSized: () {
                  final next = _sizing;
                  setState(() => _sizing = null);
                  if (next != null) _save(next);
                },
                onFit: (column) => _save(
                  columns.resize(
                    column,
                    neededWidth(
                      context,
                      column,
                      _rows,
                      line: columns.lines.contains(column),
                    ),
                  ),
                ),
                onMenu: (from, column, point) => window.openMenu(
                  from,
                  width: 230,
                  point: point,
                  builder: (_) => HeadMenu(
                    option: _option,
                    column: column,
                    window: window,
                    onConfigure: _configure,
                  ),
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Focus(
                        focusNode: window.listFocus,
                        onKeyEvent: _key,
                        onFocusChange: (_) => setState(() {}),
                        child: MouseRegion(
                          onEnter: (_) => _over = true,
                          onExit: (_) => _over = false,
                          child: KeyedSubtree(
                            key: _list,
                            child:
                                _instead(look) ??
                                _listOf(columns, fitted, countIt: countIt),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: AnimatedSwitcher(
                        duration: motion(context, 150),
                        child: answer == null
                            ? const SizedBox.shrink()
                            : _Banner(
                                answer,
                                key: ValueKey(answer.title),
                                onForce: () => window.end(
                                  const [],
                                  Signal.force,
                                  request: answer.request,
                                ),
                                onClose: window.ending.close,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _listOf(TaskColumns columns, Fitted fitted, {required bool countIt}) =>
      ListBar(
        controller: _scroll,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: ListView.builder(
            controller: _scroll,
            padding: EdgeInsets.zero,
            itemExtent: _height,
            itemCount: _rows.length,
            itemBuilder: (context, i) {
              final row = _rows[i];
              return TableRowOf(
                key: ValueKey(row.key),
                window: window,
                row: row,
                columns: columns,
                fitted: fitted,
                height: _height,
                countIt: countIt,
                onTap: () => _tap(row),
                onMenu: (point) => _rowMenu(context, row, point),
                onFold: () => _fold(row, open: !row.open!),
              );
            },
          ),
        ),
      );

  /// What stands in the place of the list, when there is none.
  Widget? _instead(PopupLook look) {
    final feed = window.feed, search = window.search.text.trim();
    if (feed.broken) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 28,
                color: look.colors.dim,
              ),
              const SizedBox(height: 8),
              Text('Could not read the processes', style: look.title),
              const SizedBox(height: 2),
              Text('The rest of the manager still works.', style: look.note),
              const SizedBox(height: 12),
              PopupButton('Try again', onTap: feed.again),
            ],
          ),
        ),
      );
    }
    if (_rows.isNotEmpty) return null;
    return Center(
      child: Text(
        feed.processes == null
            ? 'Reading…'
            : search.isEmpty
            ? 'Nothing to show'
            : 'Nothing matches “$search”',
        style: look.body.copyWith(color: look.colors.dim),
      ),
    );
  }

  // The line below.

  Widget _status(BuildContext context) => SizedBox(
    height: 18 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 3.0),
    child: Text(
      _said(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: PopupLook.of(context).note,
    ),
  );

  String _said() {
    if (window.feed.broken || window.feed.processes == null) return '';
    if (_rows.isEmpty) return 'No results';
    final chosen = _chosen;
    String all(int n) =>
        _apps ? count(n, 'application') : count(n, 'process', 'processes');
    if (chosen.isEmpty) return all(_rows.length);
    if (chosen.length > 1) {
      final not = chosen.where((row) => !row.canEnd).length;
      return '${all(chosen.length)} selected'
          '${not == 0 ? '' : ', $not of them cannot be ended here'}';
    }
    final row = chosen.first;
    if (row.isBackground) {
      return 'Background Services cannot be quit as a whole. '
          'End them one by one in Processes.';
    }
    if (row.isApp) {
      return '${row.name} · '
          '${count(row.processes.length, 'process', 'processes')}';
    }
    if (!row.canEnd) {
      return row.proc.owner == Owner.person
          ? '${row.name} belongs to ${row.proc.user}. '
                'It cannot be ended here.'
          : '${row.name} belongs to the system. It cannot be ended here.';
    }
    return '${row.name} · PID ${row.proc.pid}'
        '${row.proc.started == null ? '' : ' · started ${clockTime(row.proc.started!)}'}';
  }
}

class _Search extends StatelessWidget {
  const _Search({required this.window, required this.onDown});
  final TaskWindowState window;

  /// The arrow down goes on to the list.
  final VoidCallback onDown;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.arrowDown): onDown},
      child: ListenableBuilder(
        listenable: window.searchFocus,
        builder: (context, field) => DecoratedBox(
          decoration: SmoothBox(
            borderRadius: BorderRadius.circular(look.row),
            color: colors.card,
            border: window.searchFocus.hasFocus
                ? Border.all(color: colors.ink, width: 1.5)
                : null,
          ),
          child: field,
        ),
        child: SizedBox(
          height: 36,
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(Icons.search_rounded, size: 18, color: colors.dim),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: window.search,
                  focusNode: window.searchFocus,
                  autocorrect: false,
                  style: look.body,
                  cursorColor: colors.ink,
                  inputFormatters: [
                    FilteringTextInputFormatter.singleLineFormatter,
                  ],
                  decoration: InputDecoration.collapsed(
                    hintText: 'Search',
                    hintStyle: look.body.copyWith(color: colors.dim),
                  ),
                ),
              ),
              if (window.search.text.isNotEmpty)
                PopupIconButton(
                  Icons.close_rounded,
                  'Clear the search',
                  size: 32,
                  iconSize: 16,
                  onTap: () {
                    window.search.clear();
                    window.searchFocus.requestFocus();
                  },
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// How it goes, over the end of the list, so that no row moves.
class _Banner extends StatelessWidget {
  const _Banner(
    this.answer, {
    super.key,
    required this.onForce,
    required this.onClose,
  });
  final Answer answer;
  final VoidCallback onForce, onClose;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final icon = switch (answer.said) {
      Said.closing => Icons.hourglass_top_rounded,
      Said.closed => Icons.check_circle_outline_rounded,
      Said.denied => Icons.error_outline_rounded,
      Said.stuck || Said.gone => Icons.info_outline_rounded,
    };
    return DecoratedBox(
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(look.theme.scaledRadius(14)),
        color: Color.alphaBlend(colors.block, colors.surface),
        border: Border.all(color: colors.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: answer.note.isEmpty ? 48 : 60),
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 6),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: answer.said == Said.denied ? colors.error : colors.ink,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        answer.title,
                        style: look.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (answer.note.isNotEmpty)
                        Text(answer.note, style: look.note),
                    ],
                  ),
                ),
              ),
              if (answer.request != null) ...[
                DangerButton('Force quit', onTap: onForce),
                const SizedBox(width: 4),
              ],
              if (answer.said != Said.closing)
                PopupIconButton(
                  Icons.close_rounded,
                  'Close the message',
                  onTap: onClose,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
