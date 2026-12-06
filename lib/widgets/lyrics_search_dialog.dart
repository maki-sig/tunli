import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/lrclib_client.dart';
import 'lyrics_form_dialog.dart';

class LyricsSearchDialog extends StatefulWidget {
  const LyricsSearchDialog({
    super.key,
    required this.client,
    required this.trackName,
    required this.artistName,
  });

  final LrclibClient client;
  final String trackName, artistName;

  @override
  State<LyricsSearchDialog> createState() => _LyricsSearchDialogState();
}

class _LyricsSearchDialogState extends State<LyricsSearchDialog> {
  final _formKey = GlobalKey();
  final _trackFocus = FocusNode();
  final _artistFocus = FocusNode();
  late final _track = TextEditingController(text: widget.trackName);
  late final _artist = TextEditingController(text: widget.artistName);
  List<LrclibLyrics> _results = [];
  String? _message;
  bool _searching = false;

  @override
  void dispose() {
    _track.dispose();
    _artist.dispose();
    _trackFocus.dispose();
    _artistFocus.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final track = _track.text.trim();
    final artist = _artist.text.trim();
    if (track.isEmpty) {
      setState(() => _message = 'Enter a track name.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _results = [];
      _message = null;
    });
    try {
      final results = await widget.client.search(
        trackName: track,
        artistName: artist,
      );
      if (!mounted) return;
      setState(() {
        _results = results.where((result) => result.usable).toList();
        if (_results.isEmpty) _message = 'No lyrics found.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _message = error is FormatException
            ? error.message
            : 'The lyrics search could not be completed.',
      );
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController controller,
    FocusNode focusNode,
    TextInputAction action,
  ) => Row(
    children: [
      SizedBox(
        width: 72,
        child: ExcludeSemantics(
          child: Text(
            label,
            style: labelText.copyWith(color: context.palette.muted),
          ),
        ),
      ),
      const SizedBox(width: AppSpacing.m),
      Expanded(
        child: Semantics(
          label: label,
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: !_searching,
              style: bodyText,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.all(10),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 36,
                  minHeight: 36,
                ),
                suffixIcon: value.text.isEmpty
                    ? null
                    : TextFieldTapRegion(
                        child: ExcludeFocus(
                          child: IconButton(
                            tooltip: 'Clear $label',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            onPressed: _searching ? null : controller.clear,
                          ),
                        ),
                      ),
              ),
              textInputAction: action,
              onSubmitted: action == TextInputAction.search && !_searching
                  ? (_) => _search()
                  : null,
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => LyricsFormDialog(
    title: 'Search lyrics',
    width: 520,
    scrollable: false,
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 560),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final form = Column(
            // Preserve the field subtree when keyboard insets move it into the scroll view.
            key: _formKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field('Track name', _track, _trackFocus, TextInputAction.next),
              const SizedBox(height: AppSpacing.s),
              _field(
                'Artist name',
                _artist,
                _artistFocus,
                TextInputAction.search,
              ),
              if (_searching)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.m),
                  child: LinearProgressIndicator(),
                ),
              if (_message case final message?)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.m),
                  child: Semantics(liveRegion: true, child: Text(message)),
                ),
              const SizedBox(height: AppSpacing.s),
            ],
          );
          final hasResults = _results.isNotEmpty;
          final results = SliverList.builder(
            itemCount: _results.length,
            itemBuilder: (_, index) =>
                LyricsSearchResultTile(index: index, result: _results[index]),
          );
          final disclaimer = Padding(
            padding: const EdgeInsets.only(top: AppSpacing.s),
            child: Text(
              'Lyrics results are provided by LRCLIB. Availability and accuracy may vary.',
              style: context.metaText,
            ),
          );

          // Very short viewports (such as when the keyboard is open) need
          // room to scroll to the fields while keeping the dialog actions fixed.
          final minPinnedHeight =
              140 + 5 * MediaQuery.textScalerOf(context).scale(14);
          if (constraints.maxHeight < minPinnedHeight) {
            return CustomScrollView(
              primary: false,
              shrinkWrap: !hasResults,
              slivers: [
                SliverToBoxAdapter(child: form),
                if (hasResults) results,
                SliverToBoxAdapter(child: disclaimer),
              ],
            );
          }

          return Column(
            mainAxisSize: hasResults ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              form,
              if (hasResults)
                Expanded(
                  child: CustomScrollView(primary: false, slivers: [results]),
                ),
              disclaimer,
            ],
          );
        },
      ),
    ),
    actions: [
      FilledButton(
        onPressed: _searching ? null : _search,
        child: const Text('Search'),
      ),
    ],
  );
}

class LyricsSearchResultTile extends StatelessWidget {
  const LyricsSearchResultTile({
    super.key,
    required this.index,
    required this.result,
  });

  final int index;
  final LrclibLyrics result;

  @override
  Widget build(BuildContext context) => ListTile(
    key: ValueKey('lyrics-search-result-$index'),
    contentPadding: EdgeInsets.zero,
    title: Text(result.trackName),
    subtitle: Text(
      [
        if (result.artistName.isNotEmpty) result.artistName,
        if (result.albumName case final album? when album.isNotEmpty) album,
        if (result.duration case final duration?) clockTime(duration),
        result.hasSynced ? 'Synced' : 'Plain text',
      ].join(' · '),
    ),
    onTap: () => Navigator.pop(context, result),
  );
}
