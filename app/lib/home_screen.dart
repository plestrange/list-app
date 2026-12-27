import 'dart:async';

import 'package:flutter/material.dart' hide Page;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'auth/auth_service.dart';
import 'data/folder_repository.dart';
import 'folders/folder_dialogs.dart';
import 'data/positions.dart';
import 'folders/folder_list.dart';
import 'data/models.dart';
import 'data/page_repository.dart';
import 'home/home_sections.dart';
import 'home/home_tab.dart';
import 'sync_mark.dart';

/// Home, at least this wide, has its tabs down the side instead of along the
/// bottom.
const _railWidth = 600.0;

/// The home screen: its tabs, the folder sections of the one showing, and the
/// top bar.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Keeps the sections when the phone is turned and they move beside the tabs: a
  /// dialog opened from one still has to act when it closes.
  final _sectionsKey = GlobalKey();

  /// The menu + opens on Everything.
  final _menu = MenuController();
  bool _menuOpen = false;

  void _menuChanged({required bool open}) {
    if (mounted) setState(() => _menuOpen = open);
  }

  static const _icons = {
    HomeTab.everything: (Icons.dashboard_outlined, Icons.dashboard),
    HomeTab.notes: (Icons.description_outlined, Icons.description),
    HomeTab.lists: (Icons.shopping_cart_outlined, Icons.shopping_cart),
  };

  @override
  Widget build(BuildContext context) {
    // Not waited for: until the stored tab is read, this is Everything.
    final tab = ref.watch(homeTabProvider).value ?? HomeTab.everything;
    void pick(int i) =>
        unawaited(ref.read(homeTabProvider.notifier).pick(HomeTab.values[i]));
    final sections = HomeSections(key: _sectionsKey, tab: tab);
    // Back closes the + menu first, as it does the app's other menus.
    return PopScope(
      canPop: !_menuOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _menu.close();
      },
      // The width home gets, which a wide window caps.
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < _railWidth
            ? _scaffold(
                tab,
                body: sections,
                bottom: NavigationBar(
                  selectedIndex: tab.index,
                  onDestinationSelected: pick,
                  destinations: [
                    for (final t in HomeTab.values)
                      NavigationDestination(
                        icon: Icon(_icons[t]!.$1),
                        selectedIcon: Icon(_icons[t]!.$2),
                        label: t.label,
                      ),
                  ],
                ),
              )
            : _scaffold(
                tab,
                body: Row(
                  children: [
                    NavigationRail(
                      scrollable: true,
                      labelType: NavigationRailLabelType.all,
                      selectedIndex: tab.index,
                      onDestinationSelected: pick,
                      destinations: [
                        for (final t in HomeTab.values)
                          NavigationRailDestination(
                            icon: Icon(_icons[t]!.$1),
                            selectedIcon: Icon(_icons[t]!.$2),
                            label: Text(t.label),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: sections),
                  ],
                ),
              ),
      ),
    );
  }

  /// The + button: makes [tab]'s kind of page in Unfiled, asking which on
  /// Everything.
  Widget _add(HomeTab tab) {
    List<Page> unfiled() {
      final folders = ref.read(foldersProvider).value ?? const <Folder>[];
      final pages = ref.read(allMyPagesProvider).value ?? const <Page>[];
      final ids = {for (final f in folders) f.id};
      return pagesIn(pages, currentUid(ref), ids, null);
    }

    void note() => unawaited(newNoteIn(ref, context, null, unfiled()));
    void list() => unawaited(newListIn(ref, context, null, unfiled()));
    Widget button(String tooltip, VoidCallback onPressed) =>
        FloatingActionButton(
          tooltip: tooltip,
          onPressed: onPressed,
          child: const Icon(Icons.add),
        );
    return switch (tab) {
      HomeTab.notes => button('New note', note),
      HomeTab.lists => button('New shopping list', list),
      HomeTab.everything => MenuAnchor(
        controller: _menu,
        onOpen: () => _menuChanged(open: true),
        onClose: () => _menuChanged(open: false),
        consumeOutsideTap: true,
        menuChildren: [
          MenuItemButton(
            leadingIcon: Icon(_icons[HomeTab.notes]!.$1),
            onPressed: note,
            child: const Text('New note'),
          ),
          MenuItemButton(
            leadingIcon: Icon(_icons[HomeTab.lists]!.$1),
            onPressed: list,
            child: const Text('New shopping list'),
          ),
        ],
        builder: (_, menu, _) =>
            button('New', () => menu.isOpen ? menu.close() : menu.open()),
      ),
    };
  }

  Widget _scaffold(HomeTab tab, {required Widget body, Widget? bottom}) {
    final user =
        ref.watch(currentUserProvider).value ??
        ref.read(authServiceProvider).current;
    return Scaffold(
      floatingActionButton: _add(tab),
      bottomNavigationBar: bottom,
      appBar: AppBar(
        title: Text(tab.label),
        actions: [
          const SyncMark(),
          IconButton(
            tooltip: 'Search',
            icon: const Icon(Icons.search),
            onPressed: () => unawaited(context.push('/search')),
          ),
          IconButton(
            tooltip: 'Trash',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => unawaited(context.push('/trash')),
          ),
          // The other tabs hide a folder with nothing in it, as a new one is.
          if (tab == HomeTab.everything)
            IconButton(
              tooltip: 'New folder',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: () async {
                final name = await showNewFolderDialog(context);
                if (name == null) return;
                final folders = ref.read(foldersProvider).value ?? const [];
                await ref
                    .read(folderRepositoryProvider)
                    .createFolder(
                      user?.uid ?? '',
                      name,
                      position: positionAfter(
                        folders.isEmpty ? null : folders.last.position,
                      ),
                    );
              },
            ),
          PopupMenuButton<void>(
            tooltip: 'Account',
            icon: const Icon(Icons.account_circle_outlined),
            itemBuilder: (context) => [
              PopupMenuItem<void>(
                enabled: false,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(user?.name ?? ''),
                  subtitle: Text(user?.email ?? ''),
                ),
              ),
              PopupMenuItem<void>(
                onTap: () => unawaited(ref.read(authServiceProvider).signOut()),
                child: const Text('Sign out'),
              ),
            ],
          ),
        ],
      ),
      body: body,
    );
  }
}
