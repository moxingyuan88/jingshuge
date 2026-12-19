import 'package:file_selector/file_selector.dart';

/// Signature of the manuscript picker used by feature controllers.
typedef BookPicker = Future<XFile?> Function();

const _bookTypes = XTypeGroup(
  label: '书稿（TXT / EPUB / DOCX）',
  extensions: <String>['txt', 'epub', 'docx'],
);

/// Opens the system document picker for supported manuscript formats.
Future<XFile?> pickBookDraft() =>
    openFile(acceptedTypeGroups: const <XTypeGroup>[_bookTypes]);
