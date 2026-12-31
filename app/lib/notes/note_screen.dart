import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/folder_repository.dart';
import '../data/household_repository.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/shopping_repository.dart';
import '../folders/folder_list.dart' show currentUid;
import '../folders/trash_undo.dart';
import '../home/home_sections.dart' show pagesIn, placementAfter;
import '../sharing/share_menu.dart';
import '../sharing/shared_page.dart';
import '../sharing/trash_banner.dart';
import '../shopping/convert_note.dart';
import '../shopping/list_bar.dart';
import '../shopping/list_providers.dart' show aisleRulesProvider;
import '../shopping/new_list_dialog.dart';
import 'draft_store.dart';
import 'checklist_editor.dart';
import 'checklist_run_view.dart';
import 'item_bar.dart';
import 'markdown_tasks.dart';
import 'move_to_folder.dart';
import 'note_saver.dart';
import 'raw_checklist.dart';
import 'short_links.dart';

/// One note: its title and its Markdown body, shown formatted or as raw text
/// to edit. Typing saves after a pause, and when the screen closes.
class NoteScreen extends ConsumerStatefulWidget {
  const NoteScreen({
    super.key,
    required this.pageId,
    this.startEditing = false,
  });

  final String pageId;

  /// Open with the raw text showing (a new note).
  final bool startEditing;

  static const titleFieldKey = ValueKey('note-title');
  static const bodyFieldKey = ValueKey('note-body');
  static const itemFieldKey = ChecklistRunView.itemFieldKey;
  static const titlePause = Duration(milliseconds: 600);
  static const bodyPause = Duration(milliseconds: 800);

  @override
  ConsumerState<NoteScreen> createState() => _NoteScreenState();
}

class _NoteScreenState extends ConsumerState<NoteScreen> with SharedPage {
  @override
  String get sharedPageId => widget.pageId;

  @override
  void beforeClosing() => _saveLast();

  /// The page is no longer mine to save to: [_saveLast] has run.
  bool _shut = false;

  final _title = TextEditingController();
  final _body = TextEditingController();
  late final _checklist = ChecklistEditor(
    read: () => _body.text,
    write: (body, {required now}) {
      _body.text = body;
      if (now) _saveBody();
    },
  );
  late final NoteSaver _saver;
  late final PageRepository _pages;
  late ScaffoldMessengerState _messenger;

  /// The newest snapshot of the page; null until it arrives.
  Page? _page;

  /// The page's draft as the screen opened, once read. The editor waits for
  /// it: a draft is text not yet on the server, and the editor continues it.
  NoteDraft? _openDraft;
  bool _draftRead = false;

  /// The text is showing: the page and its draft have both arrived.
  bool _loaded = false;
  bool _missing = false;
  late bool _editing = widget.startEditing;
  bool _tooLong = false;

  /// The save the editor's text is based on: the version it was loaded from,
  /// then each of its own saves. It never follows a snapshot while there is
  /// unsaved typing, or the next save would replace someone else's text.
  String _baseSaveId = '';

  /// The body as last loaded or saved; the editor has unsaved typing when its
  /// text differs from this.
  String _savedBody = '';
  String _savedTitle = '';
  String _lastBodyText = '';

  /// This screen's own saves, so their snapshots aren't mistaken for someone
  /// else's.
  final _mySaveIds = <String>{};

  /// A save was refused and its copy isn't made yet (offline): the draft on
  /// the device holds this editor's text. Until the copy is made, the editor
  /// keeps saving on its refused base (each save is refused too, and its text
  /// replaces the draft) and never takes the server's text, which would let
  /// a save on the server's base replace that draft.
  bool _refused = false;

  /// Copies already announced: a copy made by a save is reported both by the
  /// save and on [NoteSaver.copies].
  final _announcedCopies = <String>{};
  late final StreamSubscription<ConflictCopied> _copies;
  late final StreamSubscription<({String pageId, String saveId})> _landed;

  /// This editor's saves not yet answered (offline they never are).
  int _inFlight = 0;
  Timer? _bodyTimer;
  Timer? _titleTimer;

  /// Saves at once when the app goes to the background or the tab closes: the
  /// process may be killed before the pause runs out.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _saver = ref.read(noteSaverProvider);
    _pages = ref.read(pageRepositoryProvider);
    _copies = _saver.copies.listen((copy) {
      if (copy.pageId == widget.pageId) _onCopied(copy);
    });
    _landed = _saver.landed.listen((landed) {
      // The save this editor is based on is the server's: not refused.
      if (landed.pageId != widget.pageId || landed.saveId != _baseSaveId) {
        return;
      }
      _refused = false;
      if (mounted) _maybeReload();
    });
    unawaited(
      _saver
          .draftFor(widget.pageId)
          .then<NoteDraft?>(
            (draft) => draft,
            onError: (Object e) {
              // Saves still refuse to write over a draft they didn't grow from.
              debugPrint('Could not read the draft: $e');
              return null;
            },
          )
          .then((draft) {
            if (!mounted) return;
            _openDraft = draft;
            _draftRead = true;
            _firstLoad();
          }),
    );
    _body.addListener(_bodyChanged);
    _title.addListener(_titleChanged);
    _checklist.addListener(_checklistChanged);
    _lifecycle = AppLifecycleListener(
      onHide: _saveNow,
      onPause: _saveNow,
      onDetach: _saveNow,
      // A browser may close a tab without reporting it hidden first; leaving
      // the window is reported as inactive.
      onInactive: kIsWeb ? _saveNow : null,
    );
    // The stream itself, not myPagesProvider: that one is worked out from this and
    // arrives a frame later, after a save's confirmation. The page would then still
    // show the old saveId, look like someone else's save, and replace the text.
    ref.listenManual(
      allMyPagesProvider,
      (_, next) => _onPages(next),
      fireImmediately: true,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _checklist
      ..removeListener(_checklistChanged)
      ..finish();
    _saveNow();
    unawaited(_copies.cancel());
    unawaited(_landed.cancel());
    _checklist.dispose();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  /// Saves what was typed, for the last time: anything more would only be refused,
  /// and could end up in a note of its own.
  void _saveLast() {
    _checklist.finish();
    _saveNow();
    _shut = true;
  }

  /// The page is in its owner's Trash, and not mine.
  bool get _readOnly => _page?.isReadOnlyFor(currentUid(ref)) ?? false;

  bool get _unsavedTyping => _body.text != _savedBody;

  /// Runs the saves waiting for a pause now (each cancels its timer). The
  /// body's draft write starts before anything else is awaited.
  void _saveNow() {
    _saveBody();
    _saveTitle();
  }

  void _onPages(AsyncValue<List<Page>> pages) {
    if (!pages.hasValue) return;
    Page? page;
    for (final p in pages.value!) {
      if (p.id == widget.pageId && p.kind == PageKind.note) page = p;
    }
    if (page == null) {
      if (_page == null) setState(() => _missing = true);
      return;
    }
    final wasReadOnly = _readOnly;
    _page = page;
    if (_readOnly && !wasReadOnly) {
      // Kept: the rules still take it, and it's there if the page is restored.
      _checklist.finish();
      _saveNow();
      _editing = false;
    }
    if (!_loaded) {
      _firstLoad();
      return;
    }
    _maybeReload();
    if (page.title != _savedTitle && _title.text == _savedTitle) {
      _savedTitle = page.title;
      _title.text = page.title;
    }
    setState(() {});
  }

  /// Shows the text once both the page and its draft have arrived: the
  /// draft's, if there is one, else the server's.
  void _firstLoad() {
    final page = _page;
    if (_loaded || !_draftRead || page == null) return;
    _loaded = true;
    _savedTitle = page.title;
    _title.text = page.title;
    final draft = _openDraft;
    if (draft != null) {
      _loadDraft(draft);
    } else {
      _loadServer(page);
    }
    setState(() {});
  }

  /// Continues [draft]'s chain of saves: shows its text and bases the next
  /// save on it, so the draft is only ever replaced by text grown from it.
  /// Unless the page already shows that save, it was refused (or is still on
  /// its way): stay refused until its copy is made, and ask the saver to make
  /// it (or, if it landed, to clear the draft).
  void _loadDraft(NoteDraft draft) {
    _savedBody = draft.body;
    _baseSaveId = draft.saveId;
    _mySaveIds.add(draft.saveId);
    _tooLong = false;
    _body.text = draft.body;
    _checklist.reset();
    _refused = _page?.saveId != draft.saveId;
    unawaited(
      _saver.reconcile().catchError(
        (Object e) => debugPrint('Could not settle drafts: $e'),
      ),
    );
  }

  /// Replaces the editor's text with [page]'s, and bases the next save on it.
  void _loadServer(Page page) {
    _savedBody = page.body;
    _baseSaveId = page.saveId;
    _tooLong = false;
    _body.text = page.body;
    _checklist.reset();
  }

  void _bodyChanged() {
    if (_body.text == _lastBodyText) return; // only the cursor moved
    _lastBodyText = _body.text;
    _bodyTimer?.cancel();
    if (_unsavedTyping) _bodyTimer = Timer(NoteScreen.bodyPause, _saveBody);
    // Each UTF-16 unit is at most 3 bytes of UTF-8: shorter text can't be over.
    final tooLong =
        _unsavedTyping &&
        _body.text.length * 3 > NoteSaver.maxBodyBytes &&
        NoteSaver.isTooLong(_body.text);
    if (tooLong != _tooLong) setState(() => _tooLong = tooLong);
  }

  /// Closing with text over the limit would lose the changes since the last
  /// save, so ask first.
  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Note too long to save'),
        content: const Text(
          'This note is over 900,000 bytes, so changes since your last save '
          "can't be kept. Shorten it, or discard those changes.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _titleChanged() {
    _titleTimer?.cancel();
    if (_title.text != _savedTitle) {
      _titleTimer = Timer(NoteScreen.titlePause, _saveTitle);
    }
  }

  void _saveTitle() {
    _titleTimer?.cancel();
    final page = _page;
    final title = _title.text;
    if (_shut || page == null || title == _savedTitle) return;
    _savedTitle = title;
    unawaited(
      _pages
          .setTitle(page.id, title)
          .catchError((Object e) => debugPrint('Could not save the title: $e')),
    );
  }

  /// Saves the body if it changed. Doesn't wait for the server: offline it never
  /// answers, and the editor's base moves to this save at once.
  void _saveBody() {
    _bodyTimer?.cancel();
    final page = _page;
    final body = _body.text;
    if (_shut || page == null || !_loaded || !_unsavedTyping) return;
    // Over the limit, [_tooLong] is set and closing asks first.
    if (NoteSaver.isTooLong(body)) return;
    final saveId = _pages.newSaveId();
    final base = _baseSaveId;
    _baseSaveId = saveId;
    _savedBody = body;
    _mySaveIds.add(saveId);
    _inFlight++;
    unawaited(
      _saver
          .save(page, body, baseSaveId: base, saveId: saveId)
          .then(
            (_) {
              // It landed, so this editor's chain is the server's.
              _refused = false;
              _saveDone();
            },
            onError: (Object e) {
              _onSaveError(e);
              _saveDone();
            },
          ),
    );
  }

  void _saveDone() {
    _inFlight--;
    if (mounted) _maybeReload();
  }

  /// Switches to the server's text when someone else saved and nothing of
  /// this editor's could still be lost by it: no unsaved typing, no save
  /// waiting for an answer (a refusal would roll back to their text, and a
  /// save on their base would replace the refused save's draft), and no
  /// refused save whose copy isn't made yet.
  void _maybeReload() {
    final page = _page;
    if (_shut || page == null || _unsavedTyping || _inFlight > 0 || _refused) {
      return;
    }
    if (page.saveId == _baseSaveId || _mySaveIds.contains(page.saveId)) return;
    setState(() => _loadServer(page));
  }

  void _onSaveError(Object error) {
    if (error is ConflictCopied) {
      _onCopied(error);
    } else if (error is DraftPending) {
      // Not saved: a draft from another chain is waiting. The saver kept the
      // save's text as a copy; continue the draft.
      if (error.copy case final copy?) _onCopied(copy);
      final page = _page;
      if (!mounted || page == null) return;
      // Typing since that save isn't in its copy: keep it too.
      if (_unsavedTyping && _body.text != error.draft.body) {
        unawaited(_saver.copyText(page, _body.text).then(_onCopied));
      }
      setState(() => _loadDraft(error.draft));
    } else if (error is NoteRescued) {
      _refused = false;
      // The page may still be in the list for a moment, as it was before my typing.
      typingKept(NoteSaver.rescuedTitle);
    } else if (error is CopyNotMade) {
      if (!_refused && !_shut) {
        _show(
          'Someone else changed this note. Your version is kept on this '
          'device and will be saved as a copy.',
        );
      }
      _refused = true;
    } else {
      debugPrint('Could not save the note: $error');
      _show("Couldn't save this note. Your text is kept on this device.");
    }
  }

  /// A refused save's text is now in [copy]: say so once. If the copy holds
  /// this editor's newest save, switch to the server's text; an older one
  /// leaves a newer refused save still waiting for its own copy.
  void _onCopied(ConflictCopied copy) {
    if (!_announcedCopies.add(copy.copyId)) return;
    _show(
      'Someone else changed this note. Your version is saved as '
      '"${copy.title}".',
      queue: true,
    );
    if (copy.draftSaveId != _baseSaveId) return;
    _refused = false;
    // With unsaved typing, keep it: its save is refused too and becomes a
    // copy, after which the editor reloads.
    if (mounted) _maybeReload();
  }

  /// Shows [message], replacing the current snackbar; with [queue], after it.
  void _show(String message, {bool queue = false}) {
    if (!queue) _messenger.hideCurrentSnackBar();
    _messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  void _setEditing(bool editing) {
    _checklist.finish();
    if (!editing) _saveBody();
    setState(() => _editing = editing);
  }

  /// Makes the raw text's current line a checklist item, and edits it in the
  /// formatted view where that's possible.
  void _startChecklist() {
    final selection = _body.selection;
    final (:body, :index, :cursor) = startChecklist(
      _body.text,
      selection.isValid ? selection.start : _body.text.length,
    );
    if (index == null) {
      _body.value = TextEditingValue(
        text: body,
        selection: TextSelection.collapsed(offset: cursor),
      );
      return;
    }
    setState(() => _editing = false);
    _checklist.open(body, index);
  }

  int? _shownItem;

  void _checklistChanged() {
    if (!mounted) return;
    setState(() {});
    // The field moves between rows without the scrolling that typing gets.
    if (_checklist.editing == _shownItem) return;
    _shownItem = _checklist.editing;
    if (_shownItem == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _checklist.fieldKey.currentContext;
      if (field == null || !field.mounted) return;
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        unawaited(Scrollable.ensureVisible(field, alignmentPolicy: policy));
      }
    });
  }

  Future<void> _move() async {
    final page = _page;
    if (page != null) await pickFolderAndMove(context, ref, page);
  }

  Future<void> _delete() async {
    final page = _page;
    if (page == null) return;
    // Save what was typed first; the page is gone from the lists after this.
    _checklist.finish();
    _saveBody();
    _saveTitle();
    await trashAndLeave(context, _pages, page.id);
  }

  /// Sends what was typed, so that leaving doesn't overtake it.
  Future<void> _beforeLeaving() async {
    _saveLast();
    leaving();
    await _saver.sent();
  }

  /// Whether the note is mine and there is anything for [_convert] to put on a list.
  /// Not while the note is too long to save: what was typed would be lost. Nor while
  /// it isn't known who in the household a shared note's list can be shared with.
  bool get _canConvert {
    final page = _page;
    if (_tooLong || page == null || !page.isOwnedBy(currentUid(ref))) {
      return false;
    }
    final others = ref.read(othersProvider);
    if (page.sharedWith.isNotEmpty && (others.isLoading || !others.hasValue)) {
      return false;
    }
    final (:toBuy, :remembered, leftBehind: _) = readChecklist(_body.text);
    return toBuy.isNotEmpty || remembered.isNotEmpty;
  }

  /// Makes a shopping list of this note's checklist, in its place, moves the
  /// note to Trash and opens the list, which is shared with the same people. The
  /// note itself doesn't change: a page's
  /// kind never does.
  Future<void> _convert() async {
    final rules = await ref.read(aisleRulesProvider.future);
    if (!mounted) return;
    final offered = readChecklist(_body.text);
    final made = await showNewListDialog(
      context,
      hasRules: rules != null,
      title: 'Convert to shopping list',
      action: 'Convert',
      initialName: _title.text.trim(),
      details: convertDetails(
        toBuy: offered.toBuy.length,
        remembered: offered.remembered.length,
        leftBehind: offered.leftBehind,
      ),
    );
    final page = _page;
    if (made == null || page == null || !mounted) return;
    // As for Delete: the page is gone from the lists after this.
    _checklist.finish();
    _saveBody();
    _saveTitle();

    final uid = currentUid(ref);
    final folders = ref.read(foldersProvider).value ?? const <Folder>[];
    final mine = ref.read(allMyPagesProvider).value ?? const <Page>[];
    // Read again: the text may have changed under the dialog.
    final read = readChecklist(_body.text);
    final aisles = made.groceryAisles ? rules : null;
    // The rules refuse a list shared with anyone who has left the household.
    final sharedWith = [
      for (final person in ref.read(othersProvider).value ?? const <Person>[])
        if (page.sharedWith.contains(person.uid)) person.uid,
    ];
    final listId = ref
        .read(shoppingRepositoryProvider)
        .createList(
          uid,
          placement:
              page.placementFor(uid) ??
              placementAfter(
                pagesIn(
                  mine,
                  uid,
                  {for (final f in folders) f.id},
                  null,
                  DateTime.now(),
                ),
                uid,
                null,
              ),
          title: made.name,
          starterAisles: aisles?.aisles ?? const [],
          toBuy: [
            for (final name in read.toBuy)
              (name: name, ruleAisle: aisles?.match(name)),
          ],
          remembered: read.remembered,
          sharedWith: sharedWith,
        );
    // Only now that the list is on its way. Never waited for: offline, these
    // writes don't complete.
    void write(Future<void> written) => unawaited(
      written.catchError((Object e) => debugPrint('Could not convert: $e')),
    );
    final pages = _pages;
    write(pages.trashPage(page.id));

    // The bar outlives this screen.
    final router = GoRouter.of(context);
    unawaited(router.pushReplacement('/list/$listId'));
    showListBar(
      _messenger,
      'Converted. The note is in Trash',
      onUndo: () {
        write(pages.restorePage(page.id));
        // Or it would stay behind on their phones, in my Trash.
        for (final person in sharedWith) {
          write(pages.unsharePage(listId, person));
        }
        write(pages.trashPage(listId));
        if (router.state.uri.path == '/list/$listId') {
          unawaited(router.pushReplacement('/note/${page.id}'));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // For the menu and the banner.
    final others = ref.watch(othersProvider).value ?? const <Person>[];
    if (!_loaded) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          // A new note may not be in the list for a moment.
          child: _missing && !widget.startEditing
              ? const Text('Note not found')
              : const CircularProgressIndicator(),
        ),
      );
    }
    return PopScope(
      canPop: !_tooLong,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmDiscard());
      },
      child: _scaffold(theme, others),
    );
  }

  Widget _scaffold(ThemeData theme, List<Person> others) {
    final readOnly = _readOnly;
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (!readOnly)
            IconButton(
              tooltip: _editing ? 'Done' : 'Edit',
              icon: Icon(_editing ? Icons.check : Icons.edit_outlined),
              onPressed: () => _setEditing(!_editing),
            ),
          PopupMenuButton<void>(
            tooltip: 'Note menu',
            itemBuilder: (context) => [
              PopupMenuItem<void>(
                onTap: () => unawaited(_move()),
                child: const Text('Move to folder'),
              ),
              if (_canConvert)
                PopupMenuItem<void>(
                  onTap: () => unawaited(_convert()),
                  child: const Text('Convert to shopping list'),
                ),
              if (_page case final page?) ...[
                ...sharingItems(
                  this.context,
                  ref,
                  page,
                  beforeLeaving: _beforeLeaving,
                ),
                if (page.isOwnedBy(currentUid(ref)))
                  PopupMenuItem<void>(
                    onTap: () => unawaited(_delete()),
                    child: const Text('Delete'),
                  ),
              ],
            ],
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_page case final page? when readOnly)
            TrashBanner(page: page, ownerName: nameOf(others, page.ownerUid)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              readOnly: readOnly,
              key: NoteScreen.titleFieldKey,
              controller: _title,
              style: theme.textTheme.headlineSmall,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Title',
                border: InputBorder.none,
              ),
            ),
          ),
          if (_tooLong)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'This note is too long to save.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          Expanded(child: _editing ? _editor() : _formatted(theme)),
          if (_editing) _rawBar(),
          if (_checklist.editing != null) ItemBar(editor: _checklist),
        ],
      ),
    );
  }

  Widget _editor() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: TextField(
      key: NoteScreen.bodyFieldKey,
      controller: _body,
      autofocus: true,
      expands: true,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textAlignVertical: TextAlignVertical.top,
      textCapitalization: TextCapitalization.sentences,
      inputFormatters: [ChecklistEnterFormatter()],
      decoration: const InputDecoration(
        hintText: 'Write in Markdown',
        border: InputBorder.none,
      ),
    ),
  );

  /// Under the raw text, just above the keyboard on a phone.
  Widget _rawBar() => TextFieldTapRegion(
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.checklist),
            label: const Text('Checklist'),
            onPressed: _startChecklist,
          ),
        ),
      ),
    ),
  );

  Widget _formatted(ThemeData theme) {
    final readOnly = _readOnly;
    void onTapLink(String text, String? href, String title) {
      final uri = href == null ? null : Uri.tryParse(href);
      if (uri != null) {
        unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
      }
    }

    Widget image(Uri uri, String? title, String? alt) =>
        uri.scheme == 'https' || uri.scheme == 'http'
        ? Image.network(
            uri.toString(),
            errorBuilder: (context, error, stack) => Text(alt ?? ''),
          )
        : Text(alt ?? '');

    // A single line break shows as a new line (owner's choice, 2026-12-22), as
    // in Keep and chat apps; standard Markdown would join the lines. The
    // stored text is unchanged.
    Widget markdown(
      String data, {
      Widget Function(bool value)? checkboxBuilder,
      TextStyle? style,
    }) => MarkdownBody(
      data: data,
      softLineBreak: true,
      inlineSyntaxes: shortLinkSyntaxes(),
      checkboxBuilder: checkboxBuilder,
      onTapLink: onTapLink,
      imageBuilder: image,
      styleSheet: style == null
          ? null
          : MarkdownStyleSheet.fromTheme(theme).copyWith(p: style),
    );

    // Each part is a sliver. Checklists show as runs whose ticked items fold
    // away; everything else is Markdown. Tasks inside blockquotes stay in the
    // Markdown, where the widget builds their checkboxes in order, all in one
    // go each parse: number them from 0 within each parse and map to their task
    // index.
    Widget segment(int position, ViewSegment part) {
      switch (part) {
        case ChecklistRun():
          return ChecklistRunView(
            run: part,
            editor: _checklist,
            readOnly: readOnly,
            markdownBuilder: (text, style) => markdown(text, style: style),
          );
        case MarkdownSegment(:final text, :final taskIndexes):
          if (text.trim().isEmpty) {
            return const SliverToBoxAdapter(child: SizedBox(height: 12));
          }
          var next = 0;
          var parsing = false;
          Widget checkbox(bool value) {
            if (!parsing) {
              parsing = true;
              next = 0;
              scheduleMicrotask(() => parsing = false);
            }
            final k = next++;
            final index = k < taskIndexes.length ? taskIndexes[k] : -1;
            return Checkbox(
              value: value,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: readOnly ? null : (_) => _checklist.tick(index),
            );
          }

          // The widget re-reads its text only when the text changes, keeping
          // its old boxes; key it by its task indexes so a remote edit that
          // renumbers them builds fresh boxes, and so does turning read-only.
          return SliverToBoxAdapter(
            key: ValueKey('md-$position-$readOnly-${taskIndexes.join(',')}'),
            child: markdown(text, checkboxBuilder: checkbox),
          );
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: readOnly
          ? null
          : () => _checklist.editing == null
                ? _setEditing(true)
                : _checklist.finish(),
      child: CustomScrollView(
        // Builds every row, on screen or not: the field being edited must be
        // there to take the focus, and to keep it when scrolled away.
        scrollCacheExtent: const ScrollCacheExtent.pixels(1e7),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: _checklist.shown.isEmpty
                ? SliverToBoxAdapter(
                    child: Text(
                      readOnly ? 'Empty note' : 'Tap to write',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : SliverMainAxisGroup(
                    slivers: [
                      for (final (i, part) in splitForView(
                        _checklist.shown,
                      ).indexed)
                        segment(i, part),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
