import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/fitting_room_models.dart';
import '../../../core/theme/closet_colors.dart';
import '../../../core/theme/closet_typography.dart';
import '../view_models/fitting_room_view_model.dart';

class RoomCommentsSheet extends StatefulWidget {
  const RoomCommentsSheet({
    super.key,
    this.initialLookId,
    this.initialLookTitle,
  });

  final String? initialLookId;
  final String? initialLookTitle;

  @override
  State<RoomCommentsSheet> createState() => _RoomCommentsSheetState();
}

class _RoomCommentsSheetState extends State<RoomCommentsSheet> {
  final _controller = TextEditingController();
  bool _sending = false;
  bool _filterByLook = true;

  @override
  void initState() {
    super.initState();
    _filterByLook = widget.initialLookId != null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit(FittingRoomViewModel vm) async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final targetLookId = _filterByLook ? widget.initialLookId : null;
    final ok = await vm.sendComment(text, lookId: targetLookId);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final vm = context.watch<FittingRoomViewModel>();
    final hasLookScope = widget.initialLookId != null;
    final comments = (hasLookScope && _filterByLook)
        ? vm.commentsForLook(widget.initialLookId!)
        : vm.comments;
    final lookTitlesById = {for (final l in vm.looks) l.id: l.title};
    final isOpen = vm.activeRoom?.isOpen ?? false;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.hairlineSand,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Góp ý trong phòng', style: textTheme.headlineMedium),
                  ),
                ),
                Semantics(
                  label: '${comments.length} góp ý',
                  child: ExcludeSemantics(
                    child: Text(
                      '${comments.length}',
                      style: ClosetTypography.tabular(
                        textTheme.labelLarge?.copyWith(color: colors.warmUmber),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (hasLookScope) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    key: const Key('comments_filter_look'),
                    label: Text(widget.initialLookTitle ?? 'Bộ đang xem'),
                    selected: _filterByLook,
                    onSelected: (_) => setState(() => _filterByLook = true),
                  ),
                  ChoiceChip(
                    key: const Key('comments_filter_all'),
                    label: const Text('Cả phòng'),
                    selected: !_filterByLook,
                    onSelected: (_) => setState(() => _filterByLook = false),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: comments.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          'Chưa có góp ý nào. Hãy để lại nhận xét ngắn cho bộ đang ghép.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.warmUmber,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: comments.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final comment = comments[index];
                        final lookTag = (!_filterByLook && comment.lookId != null)
                            ? lookTitlesById[comment.lookId!]
                            : null;
                        return _CommentTile(
                          comment: comment,
                          lookTag: lookTag,
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('room_comment_input'),
                    controller: _controller,
                    enabled: isOpen && !_sending,
                    maxLength: 200,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submit(vm),
                    decoration: InputDecoration(
                      labelText: 'Góp ý',
                      hintText: isOpen
                          ? 'Góp ý nhanh (tối đa 200 ký tự)...'
                          : 'Phòng đã đóng',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  enabled: isOpen && !_sending,
                  label: 'Gửi góp ý',
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Material(
                      color: isOpen ? colors.espressoBlack : colors.warmPebble,
                      shape: const CircleBorder(),
                      child: InkWell(
                        key: const Key('send_room_comment_button'),
                        customBorder: const CircleBorder(),
                        onTap: isOpen && !_sending ? () => _submit(vm) : null,
                        child: Icon(
                          Icons.send_rounded,
                          size: 20,
                          color: isOpen ? colors.canvas : colors.warmUmber,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment, this.lookTag});

  final RoomComment comment;
  final String? lookTag;

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final hh = comment.createdAt.hour.toString().padLeft(2, '0');
    final mm = comment.createdAt.minute.toString().padLeft(2, '0');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.softStone,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.hairlineSand),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  comment.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.charcoalInk,
                  ),
                ),
              ),
              if (lookTag != null) ...[
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: colors.terracottaWash,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    lookTag!,
                    style: textTheme.labelSmall?.copyWith(
                      color: colors.deepTerracottaInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              Text(
                '$hh:$mm',
                style: ClosetTypography.tabular(
                  textTheme.bodySmall?.copyWith(color: colors.warmUmber),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(comment.text, style: textTheme.bodyMedium),
        ],
      ),
    );
  }
}
