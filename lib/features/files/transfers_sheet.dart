import 'package:flutter/material.dart';

import '../../app/theme/cloudora_theme.dart';
import '../../core/format_bytes.dart';
import '../../domain/transfers/transfer_manager.dart';
import '../../domain/transfers/transfer_models.dart';
import '../../domain/transfers/transfer_summary.dart';
import '../../l10n/app_localizations.dart';
import 'files_controller.dart';

String failureText(AppLocalizations l, TransferFailureKind? kind) =>
    switch (kind) {
      TransferFailureKind.network => l.failNetwork,
      TransferFailureKind.rateLimited => l.failRate,
      TransferFailureKind.rejected => l.failRejected,
      TransferFailureKind.localFile => l.failLocal,
      TransferFailureKind.storage => l.failStorage,
      TransferFailureKind.remoteMissing => l.failRemoteMissing,
      _ => l.failUnknown,
    };

/// Bottom sheet listing uploads and downloads.
class TransfersSheet extends StatelessWidget {
  const TransfersSheet({required this.controller, super.key});

  final FilesController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.transfers;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Gaps.md,
                    Gaps.md,
                    Gaps.sm,
                    Gaps.sm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.transfersTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      TextButton(
                        onPressed: items.any((t) => t.state.isFinished)
                            ? controller.clearFinishedTransfers
                            : null,
                        child: Text(l.transferClear),
                      ),
                    ],
                  ),
                ),
                _controls(context, l),
                if (!TransferSummary.of(items).isIdle)
                  _summary(context, l, items),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(Gaps.lg),
                    child: Text(l.transfersEmpty, textAlign: TextAlign.center),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) => _TransferTile(
                        transfer: items[i],
                        controller: controller,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

extension on TransfersSheet {
  Widget _controls(BuildContext context, AppLocalizations l) => Padding(
    padding: const EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.sm, Gaps.sm),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Gaps.sm,
      children: [
        FilterChip(
          key: const Key('transfers-pause'),
          avatar: Icon(
            controller.queuePaused ? Icons.play_arrow : Icons.pause,
            size: 18,
          ),
          label: Text(
            controller.queuePaused
                ? l.transferResumeQueue
                : l.transferPauseQueue,
          ),
          selected: controller.queuePaused,
          onSelected: controller.setQueuePaused,
        ),
        if (controller.wifiOnlyAvailable)
          FilterChip(
            key: const Key('transfers-wifi-only'),
            avatar: const Icon(Icons.wifi, size: 18),
            label: Text(
              controller.waitingForWifi ? l.wifiOnlyWaiting : l.wifiOnly,
            ),
            selected: controller.wifiOnly,
            onSelected: controller.setWifiOnly,
          ),
        Text(l.transferParallel),
        SegmentedButton<int>(
          key: const Key('transfers-parallel'),
          showSelectedIcon: false,
          segments: [
            for (
              var n = TransferManager.minParallel;
              n <= TransferManager.maxParallel;
              n++
            )
              ButtonSegment(value: n, label: Text('$n')),
          ],
          selected: {controller.parallelLimit},
          onSelectionChanged: (v) => controller.setParallelLimit(v.single),
        ),
      ],
    ),
  );

  Widget _summary(
    BuildContext context,
    AppLocalizations l,
    List<Transfer> items,
  ) {
    final s = TransferSummary.of(items);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.sm, Gaps.sm),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Gaps.sm,
        children: [
          Text(
            l.transfersSummary(s.running, s.queued, s.failed),
            key: const Key('transfers-summary'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (s.failed > 0)
            TextButton(
              key: const Key('transfers-retry-all'),
              onPressed: controller.retryFailedTransfers,
              child: Text(l.transferRetryAll),
            ),
          if (s.active > 0)
            TextButton(
              key: const Key('transfers-cancel-all'),
              onPressed: controller.cancelActiveTransfers,
              child: Text(l.transferCancelAll),
            ),
        ],
      ),
    );
  }
}

class _TransferTile extends StatelessWidget {
  const _TransferTile({required this.transfer, required this.controller});

  final Transfer transfer;
  final FilesController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = transfer;
    final status = switch (t.state) {
      TransferState.queued => l.transferQueued,
      TransferState.running => l.transferRunning,
      TransferState.succeeded => l.transferDone,
      TransferState.failed => l.transferFailed,
      TransferState.cancelled => l.transferCancelled,
      TransferState.interrupted => l.transferInterrupted,
    };
    final detail = switch (t.state) {
      TransferState.failed => '$status. ${failureText(l, t.failureKind)}',
      TransferState.succeeded when t.kind == TransferKind.download =>
        l.transferSavedTo(t.localPath),
      TransferState.running when t.totalBytes > 0 =>
        '$status · ${formatBytes(t.doneBytes)} / ${formatBytes(t.totalBytes)}',
      _ => status,
    };
    return ListTile(
      leading: Icon(
        t.kind == TransferKind.upload
            ? Icons.upload_outlined
            : Icons.download_outlined,
      ),
      title: Text(t.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(detail),
          if (t.state == TransferState.running) ...[
            const SizedBox(height: Gaps.xs),
            LinearProgressIndicator(value: t.fraction),
          ],
        ],
      ),
      isThreeLine: t.state == TransferState.running,
      trailing: t.state.isActive
          ? IconButton(
              tooltip: l.cancel,
              icon: const Icon(Icons.close),
              onPressed: () => controller.cancelTransfer(t.id),
            )
          : t.state.isRetryable
          ? TextButton(
              onPressed: () => controller.retryTransfer(t.id),
              child: Text(l.transferRetry),
            )
          : null,
    );
  }
}
