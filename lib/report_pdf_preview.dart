import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app_snack.dart';
import 'app_state.dart';
import 'estimate_pdf.dart'
    show estimateAccentColor, loadEstimatePdfTheme, readEstimateLogo;
import 'file_dialogs.dart';
import 'pdf_preview_dialog.dart';
import 'report_pdf.dart';
import 'report_tools.dart';

/// ============================================================================
///  EVERY REPORT AS A PDF, SEEN BEFORE IT IS SAVED
/// ============================================================================
///  The reports in this app - the device report, the location report, the
///  cable schedules, the tab exports - are all a stack of titled tables (see
///  [ReportSection]) and came out as a spreadsheet, a text file or a clipboard
///  copy. None of those is the thing that gets emailed to a contractor or
///  printed for a walkthrough. This draws the same sections with
///  [buildReportSectionsPdf], dressed like the estimate (logo, accent,
///  preparer from App Config), and shows it full screen before anything is
///  written - the same bargain the cost estimate's PDF makes.
/// ============================================================================

/// The report as a PDF, full screen, with Save to write it.
///
/// [fileName] is the suggested name, with or without `.pdf`. [images] is a
/// callback rather than a list because capturing a diagram is slow, and only
/// worth paying for once a PDF has actually been asked for.
Future<void> previewReportPdf(
  BuildContext context, {
  required String title,
  required List<ReportSection> sections,
  required String fileName,
  String what = 'Report',
  String subtitle = '',
  Future<List<Uint8List>> Function()? images,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final provider = context.read<AppStateProvider>();
  final Uint8List bytes;
  try {
    bytes = await buildReportSectionsPdf(
      title: title.trim().isEmpty ? what : title,
      sections: sections,
      generated: DateTime.now(),
      theme: loadEstimatePdfTheme(),
      images: images == null ? const [] : await images(),
      dress: ReportPdfDress(
        subtitle: subtitle.trim().isEmpty ? what : subtitle,
        logo: readEstimateLogo(provider.estimateLogoForExport),
        logoOnLeft: provider.estimateLogoSide == 'left',
        accent: estimateAccentColor(provider.estimateAccent),
        preparedBy: provider.estimatePreparedBy.trim(),
        preparerContact: provider.estimatePreparerContact.trim(),
        footer: 'Generated ${reportTimestamp()}',
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('Could not make the $what PDF: $e'),
        backgroundColor: snackErrorFillOn(messenger),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  final suggested =
      fileName.toLowerCase().endsWith('.pdf') ? fileName : '$fileName.pdf';
  await showPdfBytesPreview(
    context,
    key: const ValueKey('report_pdf_preview'),
    bytes: bytes,
    title: title.trim().isEmpty ? what : '$what - $title',
    onSave: () async {
      var out = await saveFileCompat(
        dialogTitle: 'Save $what PDF',
        fileName: suggested,
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (out == null) return;
      if (!out.toLowerCase().endsWith('.pdf')) out += '.pdf';
      try {
        await File(out).writeAsBytes(bytes);
        showTimedSnackBar(
          messenger,
          SnackBar(
            content: Text(
              '$what saved as ${out.split(Platform.pathSeparator).last}',
            ),
          ),
        );
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Could not save the $what PDF: $e'),
            backgroundColor: snackErrorFillOn(messenger),
          ),
        );
      }
    },
  );
}
