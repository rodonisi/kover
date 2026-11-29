import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:html/dom.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/highlight_slot_model.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_annotation.dart';
import 'package:kover/utils/extensions/document_fragment.dart';

part 'annotation_model.freezed.dart';

@freezed
class AnnotationModel({
  required final int id,
  final int? serverId,
  required final int chapterId,
  required final int pageNumber,
  required final int ownerUserId,
  final String? ownerUsername,
  required final String xPath,
  required final String endingXPath,
  required final String selectedText,
  required final String comment,
  final String? commentHtml,
  final bool containsSpoiler = false,
  final int selectedSlotIndex = 0,
  required final DateTime created,
  required final DateTime lastModified,
}) with _$AnnotationModel {
  factory fromDatabaseModel(Annotation data) => AnnotationModel(
    id: data.id,
    serverId: data.serverId,
    chapterId: data.chapterId,
    pageNumber: data.pageNumber,
    ownerUserId: data.ownerUserId,
    ownerUsername: data.ownerUsername,
    xPath: data.xPath,
    endingXPath: data.endingXPath,
    selectedText: data.selectedText,
    comment: data.comment,
    commentHtml: data.commentHtml,
    containsSpoiler: data.containsSpoiler,
    selectedSlotIndex: data.selectedSlotIndex,
    created: data.created,
    lastModified: data.lastModified,
  );

  /// The comment HTML when non-empty, or `null` for blank/empty Quill HTML.
  String? get displayCommentHtml {
    final html = commentHtml?.trim();

    if (html == null ||
        html.isEmpty ||
        !DocumentFragment.html(html).hasVisibleNodes) {
      return null;
    }

    return html;
  }

  /// Macps to the paginated EPUB render model.
  ///
  /// Returns `null` when the annotation's selected highlight slot has no color.
  PaginatedEpubAnnotation? toPaginatedEpubAnnotation(
    List<HighlightSlotModel> slots,
  ) {
    final color = slots.colorForSlot(selectedSlotIndex);
    if (color == null) return null;

    return PaginatedEpubAnnotation(
      id: id,
      serverId: serverId,
      xpath: xPath,
      endXpath: endingXPath,
      selectedText: selectedText,
      color: color,
    );
  }
}
