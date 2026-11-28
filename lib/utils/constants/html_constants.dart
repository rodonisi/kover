sealed class HtmlConstants {
  // Kover-specific constants
  static const String koverWrapperClass = 'kover-content';
  static const String leafBlockClass = 'kover-leaf-block';
  static const String resumeParagraphClass = 'kover-resume-paragraph';
  static const String nodeIndexAttribute = 'kover-node-index';
  static const String scrollIdAttribute = 'kover-scroll-id';
  static const String textIndentAttribute = 'kover-text-indent';
  static const String startsMidBlockAttribute = 'kover-starts-mid-block';
  static const String trimStartAttribute = 'kover-trim-start';
  static const String trimEndAttribute = 'kover-trim-end';
  static const String koverAnnotationIdAttribute = 'kover-annotation-id';

  /// Inline phrasing tags that do not form block boundaries.
  static const Set<String> inlineTags = {
    'em',
    'strong',
    'i',
    'b',
    'span',
    'a',
    'cite',
    'sup',
    'sub',
    'small',
    'mark',
    'code',
    'kbd',
    'samp',
    'var',
    'q',
    'abbr',
    'dfn',
    'u',
    's',
    'del',
    'ins',
    'strike',
    'font',
    'big',
    'tt',
    'nobr',
    'ruby',
    'rt',
    'rp',
    'bdi',
    'bdo',
    'time',
    'label',
    kavitaHighlightElementTag,
  };

  // Kavita-specific constants
  static const String kavitaWrapperClass = 'book-content';
  static const String kavitaPageAttribute = 'kavita-page';
  static const String kavitaPartAttribute = 'kavita-part';
  static const String kavitaNoteRefAttribute = 'kavita-note-ref';
  static const String kavitaHighlightElementTag = 'app-epub-highlight';
  static const String annotationHighlightIdPrefix = 'epub-highlight-';

  /// The canonical DOM id for the highlight belonging to [serverId].
  static String annotationHighlightId(int serverId) =>
      '$annotationHighlightIdPrefix$serverId';

  /// Reads the server annotation id from Kavita's highlight `id` attribute.
  static int? annotationServerId(Map<Object, String> attributes) {
    final id = attributes['id']?.trim();
    if (id == null || !id.startsWith(annotationHighlightIdPrefix)) return null;

    return int.tryParse(id.substring(annotationHighlightIdPrefix.length));
  }
}
