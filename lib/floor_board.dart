import 'package:flutter/material.dart';
import 'brand.dart';
import 'pos.dart';
import 'pos_dialogs.dart';
import 'reports.dart';

const _states = ['Available', 'Not Available'];
Color _color(String state) => state == 'Available' ? teal : Colors.red;

class FloorBoard extends StatefulWidget {
  const FloorBoard({
    super.key,
    required this.data,
    required this.sync,
    required this.store,
    required this.edit,
    required this.openMenu,
    this.expand,
  });
  final Overview data;
  final Restaurant store;
  final SyncState sync;
  final void Function(Future<bool>) edit;
  final VoidCallback openMenu;
  final VoidCallback? expand;
  @override
  State<FloorBoard> createState() => _FloorBoardState();
}

class _FloorBoardState extends State<FloorBoard> {
  String filter = 'All';
  Overview get data => widget.data;
  @override
  Widget build(BuildContext context) {
    final compact = widget.expand != null;
    final shown = data.tables.where(
      (t) => filter == 'All' || data.status(t) == filter,
    );
    final free = data.tables
        .where((t) => data.status(t) == 'Available')
        .fold<int>(0, (sum, t) => sum + t.seats);
    final sync = widget.sync;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Dining room', style: panelTitle),
                  const SizedBox(width: 10),
                  Icon(
                    Icons.circle,
                    size: 8,
                    color: sync == SyncState.live ? teal : muted,
                  ),
                  const SizedBox(width: 5),
                  Text(switch (sync) {
                    SyncState.live => 'Live',
                    SyncState.preview => 'Preview',
                    SyncState.connecting => 'Connecting',
                    SyncState.offline => 'Reconnecting',
                  }, style: const TextStyle(fontSize: 12, color: muted)),
                ],
              ),
              if (compact)
                TextButton(
                  onPressed: widget.expand,
                  child: const Text('Manage tables'),
                ),
            ],
          ),
          if (data.tables.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                compact
                    ? 'Add your tables to track open orders and available seats.'
                    : 'Use Add table to set up your dining room.',
                style: descriptionStyle,
              ),
            )
          else ...[
            Text(
              '${data.tables.length} tables · $free seats available',
              style: descriptionStyle,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final state in _states)
                  ChoiceChip(
                    showCheckmark: false,
                    avatar: Icon(Icons.circle, size: 10, color: _color(state)),
                    label: Text(
                      '$state  ${data.tables.where((t) => data.status(t) == state).length}',
                    ),
                    selected: filter == state,
                    onSelected: (v) =>
                        setState(() => filter = v ? state : 'All'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (shown.isEmpty)
              const Text(
                'No tables match this filter.',
                style: descriptionStyle,
              ),
            if (compact)
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final t in shown.take(12))
                    Tooltip(
                      message:
                          'Table ${t.label} · ${data.status(t)} · ${t.seats} seats',
                      child: Material(
                        color: _color(data.status(t)).withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: () => _open(t),
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 76,
                            height: 64,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.table_restaurant_rounded,
                                  color: _color(data.status(t)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: Text(
                                    t.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _color(data.status(t)),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (shown.length > 12)
                    TextButton(
                      onPressed: widget.expand,
                      child: Text('+${shown.length - 12} more'),
                    ),
                ],
              )
            else
              LayoutBuilder(
                builder: (context, box) {
                  final cols = ((box.maxWidth + 12) / 246).floor().clamp(1, 5);
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final t in shown)
                        SizedBox(
                          width: (box.maxWidth - 12 * (cols - 1)) / cols,
                          child: _card(t),
                        ),
                    ],
                  );
                },
              ),
          ],
        ],
      ),
    );
  }

  static const descriptionStyle = TextStyle(color: muted);
  bool get hasMenu => data.menu.any((d) => d.available);
  void _open(DiningTable table) {
    final ticket = data.occupied[table.id];
    if (ticket != null) {
      widget.edit(viewTicket(context, widget.store, ticket, data));
    } else if (!hasMenu) {
      widget.openMenu();
    } else {
      widget.edit(newOrder(context, widget.store, data, selected: table));
    }
  }

  Widget _card(DiningTable t) {
    final ticket = data.occupied[t.id];
    final state = data.status(t);
    final color = _color(state);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: .23)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.table_restaurant_rounded, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  state,
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
              ),
              if (ticket == null)
                IconButton(
                  tooltip: 'Edit table ${t.label}',
                  onPressed: () =>
                      widget.edit(tableEditor(context, widget.store, t)),
                  icon: const Icon(Icons.edit_outlined, size: 19, color: muted),
                )
              else
                const SizedBox(height: 48),
            ],
          ),
          Text('Table ${t.label}', style: panelTitle),
          const SizedBox(height: 5),
          Text(
            ticket == null
                ? '${t.seats} seats'
                : '${t.seats} seats · #${ticket.number} · ${money(ticket.total)}',
            style: descriptionStyle,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => _open(t),
                  child: Text(
                    ticket != null
                        ? 'View order'
                        : hasMenu
                        ? 'Start order'
                        : 'Set up menu',
                  ),
                ),
              ),
              Tooltip(
                message: ticket == null
                    ? 'Delete table ${t.label}'
                    : 'Finish the open order before deleting this table',
                child: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
                  color: const Color(0xffb42318),
                  onPressed: ticket != null
                      ? null
                      : () => widget.edit(
                          confirmItemDeletion(
                            context,
                            type: 'table',
                            name: 'Table ${t.label}',
                            details:
                                'It will no longer appear in the dining room or new orders.',
                            remove: () =>
                                widget.store.saveTable(t, archive: true),
                          ),
                        ),
                ),
              ),
              if (ticket != null)
                IconButton(
                  tooltip: 'Edit order',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => widget.edit(
                    newOrder(context, widget.store, data, editing: ticket),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
