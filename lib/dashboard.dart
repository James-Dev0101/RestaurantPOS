import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';
import 'auth.dart';
import 'brand.dart';
import 'pos.dart';
import 'menu_photo.dart';
import 'pos_dialogs.dart';
import 'reports.dart';
import 'order_history.dart';
import 'floor_board.dart';
import 'sales_reports.dart';

const _pages = [
  'Dashboard',
  'Orders',
  'Menu',
  'Tables',
  'Inventory',
  'Finance',
  'Reports',
];
const _icons = [
  Icons.dashboard_rounded,
  Icons.receipt_long_rounded,
  Icons.restaurant_menu_rounded,
  Icons.table_restaurant_rounded,
  Icons.inventory_2_outlined,
  Icons.account_balance_wallet_outlined,
  Icons.bar_chart_rounded,
];
const _filters = ['All', 'Open', 'Paid', 'Cancelled', 'Paid today'];
const _line = Color(0xffe6e9f1);

class _ChefBadge extends StatelessWidget {
  const _ChefBadge(this.size);
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size * .045),
    decoration: BoxDecoration(
      color: Colors.black,
      borderRadius: BorderRadius.circular(size * .2),
    ),
    child: SvgPicture.asset('assets/chef.svg', fit: BoxFit.contain),
  );
}

class _HeaderCloud extends CustomClipper<Path> {
  const _HeaderCloud();

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    return Path()
      ..moveTo(w * .08, h * .26)
      ..cubicTo(w * .07, h * .04, w * .19, 0, w * .26, h * .12)
      ..cubicTo(w * .33, 0, w * .44, 0, w * .50, h * .10)
      ..cubicTo(w * .59, 0, w * .72, 0, w * .77, h * .15)
      ..cubicTo(w * .90, h * .04, w * .98, h * .20, w * .95, h * .35)
      ..cubicTo(w * 1.02, h * .46, w, h * .71, w * .92, h * .76)
      ..cubicTo(w * .94, h, w * .77, h, w * .71, h * .90)
      ..cubicTo(w * .61, h * 1.02, w * .48, h, w * .44, h * .92)
      ..cubicTo(w * .34, h * 1.02, w * .20, h, w * .18, h * .86)
      ..cubicTo(w * .04, h * .94, 0, h * .75, w * .04, h * .61)
      ..cubicTo(-w * .02, h * .47, 0, h * .30, w * .08, h * .26)
      ..close();
  }

  @override
  bool shouldReclip(_HeaderCloud oldClipper) => false;
}

class Dashboard extends ConsumerStatefulWidget {
  const Dashboard(this.email, {super.key});
  final String email;
  @override
  ConsumerState<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends ConsumerState<Dashboard> {
  int page = 0, filter = 0;
  bool showLowStock = false;
  String query = '';
  String? category;
  late final Timer timer;
  late final AppLifecycleListener lifecycle;
  final scroll = ScrollController();
  bool get preview => ref.read(accountsProvider) == null;
  Restaurant get store => ref.read(restaurantProvider)!;
  void reload() {
    if (mounted && !ref.read(overviewProvider(widget.email)).isLoading) {
      ref.invalidate(overviewProvider(widget.email));
    }
  }

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        reload();
      }
    });
    lifecycle = AppLifecycleListener(onResume: reload);
  }

  @override
  void dispose() {
    timer.cancel();
    lifecycle.dispose();
    scroll.dispose();
    super.dispose();
  }

  void go(int index, {int status = 0, bool lowStock = false}) {
    if (index == page) {
      if (scroll.hasClients) scroll.jumpTo(0);
      return;
    }
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      page = index;
      showLowStock = lowStock;
      filter = status;
      query = '';
      category = null;
    });
  }

  Future<void> edit(Future<bool> result) async {
    if (await result && mounted) ref.invalidate(overviewProvider(widget.email));
  }

  Future<void> _editProfile() async {
    final data = ref.read(overviewProvider(widget.email)).value;
    final rate = data?.taxBps ?? store.profile['tax_bps'] as int? ?? 0;
    final saved = await editProfile(context, store, widget.email, rate);
    if (!mounted || !saved) return;
    ref.invalidate(overviewProvider(widget.email));
    setState(() {});
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Profile updated')));
  }

  Future<void> logout() async {
    await ref.read(actionProvider.notifier).run((service) async {
      await service.logout();
      return false;
    });
    if (mounted && ref.read(actionProvider).hasError) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign out failed. Please retry.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(overviewProvider(widget.email));
    final restaurant = ref.watch(restaurantProvider);
    final wide = MediaQuery.sizeOf(context).width >= 960;
    final data = state.value;
    final sync =
        ref.watch(floorSyncProvider(widget.email)).value ??
        SyncState.connecting;
    final busy = ref.watch(actionProvider).isLoading;
    final name = restaurant?.name ?? 'My restaurant';
    final signOut = TextButton.icon(
      onPressed: busy ? null : logout,
      icon: const Icon(Icons.logout, size: 20),
      label: const Text('Sign out'),
    );
    return Scaffold(
      backgroundColor: const Color(0xfff5f7fc),
      floatingActionButton: page == 4 && data != null
          ? FloatingActionButton.extended(
              onPressed: () => edit(stockEditor(context, store)),
              backgroundColor: blue,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add stock item'),
            )
          : null,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              labelBehavior: MediaQuery.sizeOf(context).width < 620
                  ? NavigationDestinationLabelBehavior.onlyShowSelected
                  : NavigationDestinationLabelBehavior.alwaysShow,
              selectedIndex: page,
              onDestinationSelected: go,
              backgroundColor: Colors.white,
              indicatorColor: lavender,
              destinations: [
                for (int i = 0; i < _pages.length; i++)
                  NavigationDestination(
                    icon: Icon(_icons[i]),
                    label: _pages[i],
                  ),
              ],
            ),
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Container(
                width: 222,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(right: BorderSide(color: _line)),
                ),
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: IntrinsicHeight(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 28,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipPath(
                                clipper: const _HeaderCloud(),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 14,
                                  ),
                                  color: const Color(0xffdce3fa),
                                  child: Brand(
                                    icon: SvgPicture.asset(
                                      'assets/chef.svg',
                                      width: 56,
                                      height: 56,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 28),
                              for (int i = 0; i < _pages.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Material(
                                    color: i == page
                                        ? blue
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                    child: ListTile(
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      leading: Icon(_icons[i]),
                                      textColor: i == page
                                          ? Colors.white
                                          : muted,
                                      iconColor: i == page
                                          ? Colors.white
                                          : muted,
                                      title: Text(
                                        _pages[i],
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      onTap: () => go(i),
                                    ),
                                  ),
                                ),
                              const Spacer(),
                              const Divider(height: 36),
                              ListTile(
                                onTap: _editProfile,
                                trailing: const Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  color: blue,
                                ),
                                horizontalTitleGap: 8,
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  backgroundColor: lavender,
                                  child: Icon(Icons.storefront, color: blue),
                                ),
                                title: Text(
                                  name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  widget.email,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (!preview) signOut,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Column(
                children: [
                  Container(
                    color: Colors.white,
                    padding: EdgeInsets.symmetric(
                      horizontal: wide ? 32 : 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        if (!wide)
                          const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: _ChefBadge(40),
                          ),
                        Expanded(
                          child: Text(
                            wide
                                ? 'Restaurant overview'
                                : preview
                                ? 'Preview · $name'
                                : page == 0
                                ? MaterialLocalizations.of(
                                    context,
                                  ).formatMediumDate(DateTime.now())
                                : name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (wide)
                          Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatMediumDate(DateTime.now()),
                            style: const TextStyle(color: muted),
                          ),
                        IconButton(
                          tooltip: 'Refresh',
                          onPressed: state.isLoading ? null : reload,
                          icon: const Icon(Icons.refresh_rounded, color: muted),
                        ),
                        IconButton(
                          tooltip: 'Edit profile',
                          onPressed: _editProfile,
                          icon: const Icon(
                            Icons.manage_accounts_outlined,
                            color: blue,
                          ),
                        ),
                        if (!wide && !preview) signOut,
                      ],
                    ),
                  ),
                  if (state.isLoading)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: data == null
                        ? Center(
                            child: state.hasError
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.cloud_off_outlined,
                                        size: 44,
                                        color: muted,
                                      ),
                                      const SizedBox(height: 12),
                                      const Text(
                                        'Could not load restaurant data.',
                                      ),
                                      TextButton(
                                        onPressed: reload,
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  )
                                : const CircularProgressIndicator(),
                          )
                        : RefreshIndicator(
                            onRefresh: () async {
                              try {
                                reload();
                                await ref.read(
                                  overviewProvider(widget.email).future,
                                );
                              } catch (_) {
                                /* The error state provides retry. */
                              }
                            },
                            child: SingleChildScrollView(
                              controller: scroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: EdgeInsets.all(
                                wide ? 30 : 16,
                              ).copyWith(bottom: page == 4 ? 104 : null),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 1380,
                                  ),
                                  child: _body(data, state.hasError, sync),
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 5 || hour >= 21) return 'Good night';
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  Widget _serviceActions(Overview data) {
    final open = data.open;
    if (open.isEmpty) return const SizedBox.shrink();
    final outstanding = open.fold<int>(0, (sum, ticket) => sum + ticket.total);
    final oldest = open.isEmpty
        ? null
        : open.reduce((a, b) => a.created.isBefore(b.created) ? a : b);
    final minutes = oldest == null
        ? 0
        : DateTime.now().difference(oldest.created).inMinutes;
    final elapsed = minutes < 1
        ? 'just now'
        : minutes < 60
        ? '$minutes min ago'
        : '${minutes ~/ 60}h ${minutes % 60}m ago';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          if (oldest != null) ...[
            FilledButton.tonalIcon(
              onPressed: () => go(1, status: 1),
              icon: const Icon(Icons.payments_outlined),
              label: Text('Unpaid · ${money(outstanding)}'),
            ),
            OutlinedButton.icon(
              onPressed: () => edit(viewTicket(context, store, oldest, data)),
              icon: const Icon(Icons.schedule_rounded),
              label: Text('Oldest · ${oldest.destination} · $elapsed'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _body(Overview data, bool stale, SyncState sync) {
    Widget floor({bool compact = false}) => FloorBoard(
      key: ValueKey(compact),
      data: data,
      sync: stale ? SyncState.offline : sync,
      store: store,
      edit: edit,
      openMenu: () => go(2),
      expand: compact ? () => go(3) : null,
    );
    final add = page == 2 || !data.menu.any((d) => d.available);
    final start = page != 2 && data.menu.isNotEmpty && add;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stale)
          const Text(
            'Refresh failed. Showing previous data.',
            style: TextStyle(color: Colors.red),
          ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 12,
          spacing: 10,
          children: [
            DefaultTextStyle.merge(
              style: const TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w900,
                letterSpacing: -1,
              ),
              child: page == 0
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text('$_greeting, ${store.name.trim()}'),
                        ),
                        const SizedBox(width: 10),
                        SizedBox.square(
                          dimension: MediaQuery.sizeOf(context).width < 600
                              ? 58
                              : 80,
                          child: ExcludeSemantics(
                            child: Lottie.asset(
                              'assets/happy_ramen.json',
                              repeat: false,
                              animate: !MediaQuery.disableAnimationsOf(context),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text(_pages[page]),
            ),
            if (page < 4)
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(130, 48)),
                onPressed: () => page == 3
                    ? edit(tableEditor(context, store))
                    : start
                    ? go(2)
                    : edit(
                        add
                            ? editDish(context, store, data)
                            : newOrder(context, store, data),
                      ),
                icon: Icon(
                  start && page != 3
                      ? Icons.restaurant_menu
                      : Icons.add_rounded,
                ),
                label: Text(
                  page == 3
                      ? 'Add table'
                      : start
                      ? 'Manage menu'
                      : add
                      ? 'Add menu item'
                      : 'New order',
                ),
              ),
          ],
        ),
        const SizedBox(height: 22),
        if (page == 6)
          SalesReports(widget.email, data.today)
        else if (page == 5)
          FinancePage(widget.email, data.today, store)
        else if (page == 4)
          Inventory(data, store, edit, lowStock: showLowStock)
        else if (page == 3)
          floor()
        else if (page == 0) ...[
          if (data.menu.isEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 18),
              decoration: BoxDecoration(
                color: lavender,
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Set up your menu',
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                            color: blue,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Add your first menu item to start taking orders.',
                        ),
                      ],
                    ),
                  ),
                  SvgPicture.asset('assets/chef.svg', width: 90),
                ],
              ),
            ),
          LowStockAlert(data, onTap: () => go(4, lowStock: true)),
          _serviceActions(data),
          floor(compact: true),
          const SizedBox(height: 18),
          Reports(
            data,
            onOpen: () => go(1, status: 1),
            onPaid: () => go(1, status: 4),
          ),
          const SizedBox(height: 18),
          Panel(
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Recent orders', style: panelTitle),
                    ),
                    TextButton(
                      onPressed: () => go(1),
                      child: const Text('View all'),
                    ),
                  ],
                ),
                _tickets(data.orders.take(5), data),
              ],
            ),
          ),
        ] else if (page == 1)
          OrderHistory(
            widget.email,
            data,
            filter,
            (tickets) => _tickets(tickets, data),
          )
        else ...[
          TextField(
            key: ValueKey(page),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              prefixIcon: const Icon(Icons.search),
              hintText: 'Search menu',
            ),
            onChanged: (s) => setState(() => query = s.trim().toLowerCase()),
          ),
          const SizedBox(height: 14),
          _menu(data),
        ],
      ],
    );
  }

  Widget _menu(Overview data) {
    final groups = categories(data.menu);
    final selected = groups.contains(category) ? category : null;
    final items = data.menu.where(
      (d) =>
          (selected == null || d.categoryNames.contains(selected)) &&
          ('${d.name} ${d.category}').toLowerCase().contains(query),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CategoryBar(
          groups,
          selected,
          (value) => setState(() => category = value),
        ),
        Panel(
          child: Column(
            children: [
              if (items.isEmpty) const Text('No menu items found.'),
              for (final d in items)
                InkWell(
                  onTap: () => edit(editDish(context, store, data, d)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        DishImage(
                          d.photoPath ??
                              data.stock
                                  .where((s) => s['dish_id'] == d.id)
                                  .map((s) => s['photo_path'])
                                  .whereType<String>()
                                  .firstOrNull,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.name,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                d.categoryLabel,
                                style: const TextStyle(color: muted),
                              ),
                              Wrap(
                                spacing: 12,
                                children: [
                                  Text(
                                    money(d.cents),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    d.available ? 'Available' : 'Unavailable',
                                    style: TextStyle(
                                      color: d.available ? teal : muted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit menu item',
                          icon: const Icon(
                            Icons.edit_outlined,
                            size: 20,
                            color: muted,
                          ),
                          onPressed: () =>
                              edit(editDish(context, store, data, d)),
                        ),
                        IconButton(
                          tooltip: 'Delete menu item',
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: Color(0xffb42318),
                          ),
                          onPressed: () => edit(
                            confirmItemDeletion(
                              context,
                              type: 'menu item',
                              name: d.name,
                              details:
                                  data.stock.any((s) => s['dish_id'] == d.id)
                                  ? 'Linked stock will stay in inventory with its current quantity.'
                                  : 'It will no longer be available for new orders.',
                              remove: () => store.deleteDish(d),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tickets(Iterable<Ticket> tickets, Overview data) {
    if (tickets.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('No orders to show', style: TextStyle(color: muted)),
        ),
      );
    }
    return Column(children: [for (final o in tickets) _ticket(o, data)]);
  }

  Widget _ticket(Ticket o, Overview data) {
    final color = switch (o.status) {
      'paid' => teal,
      'open' => const Color(0xffaf5904),
      _ => muted,
    };
    final local = MaterialLocalizations.of(context);
    return InkWell(
      onTap: () => edit(viewTicket(context, store, o, data)),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: _line)),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final small = box.maxWidth < 510;
            final when =
                '${local.formatShortDate(o.created)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(o.created))}';
            final badge = Container(
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(30),
              ),
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
              child: Text(
                _filters.firstWhere((f) => f.toLowerCase() == o.status),
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            );
            final amount = Text(
              money(o.total),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            );
            return Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '#${o.number}   ${o.destination}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (small)
                        Text(
                          when,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                if (!small) ...[
                  Expanded(
                    flex: 3,
                    child: Text(when, style: const TextStyle(color: muted)),
                  ),
                  badge,
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: amount,
                    ),
                  ),
                ] else
                  Flexible(
                    fit: FlexFit.tight,
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        FittedBox(child: amount),
                        const SizedBox(height: 4),
                        badge,
                      ],
                    ),
                  ),
                const Icon(Icons.chevron_right, color: muted),
              ],
            );
          },
        ),
      ),
    );
  }
}
