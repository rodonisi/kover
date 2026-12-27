import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

sealed class KoverIcons {
  // Read direction
  static const IconData ltr = LucideIcons.chevronsRight;
  static const IconData rtl = LucideIcons.chevronsLeft;

  // Reader layout
  static const IconData verticalReader = LucideIcons.moveVertical;
  static const IconData horizontalReader = LucideIcons.moveHorizontal;
  static const IconData twoPageReader = LucideIcons.columns2;
  static const IconData fitWidth = LucideIcons.chevronsLeftRight;
  static const IconData fitHeight = LucideIcons.chevronsUpDown;
  static const IconData fitContain = LucideIcons.fullscreen;
  static const IconData margins = LucideIcons.panelLeftDashed;
  static const IconData verticalMargins = LucideIcons.panelTopDashed;
  static const IconData verticalGap = LucideIcons.unfoldVertical;
  static const IconData pageGap = LucideIcons.unfoldHorizontal;
  static const IconData safeArea = LucideIcons.expand;
  static const IconData progressBar = LucideIcons.minus;
  static const IconData coverPage = LucideIcons.bookImage;

  // Reader typography
  static const IconData paragraphSpacing = LucideIcons.betweenHorizonalEnd;
  static const IconData removeParagraphIndent = LucideIcons.indentDecrease;
  static const IconData highlight = LucideIcons.highlighter;
  static const IconData letterSpacing = LucideIcons.wholeWord;
  static const IconData lineHeight = LucideIcons.listChevronsUpDown;
  static const IconData wordSpacing = LucideIcons.listMinus;
  static const IconData fontSize = LucideIcons.aLargeSmall;
  static const IconData font = LucideIcons.type;
  static const IconData textAlignLeft = LucideIcons.textAlignStart;
  static const IconData textAlignCenter = LucideIcons.textAlignCenter;
  static const IconData textAlignRight = LucideIcons.textAlignEnd;
  static const IconData textAlignJustify = LucideIcons.textAlignJustify;

  // Reader interaction
  static const IconData navigationGestures = LucideIcons.pointer;
  static const IconData immersiveMode = LucideIcons.maximize;
  static const IconData horizontalPan = LucideIcons.lockKeyhole;
  static const IconData zoomIn = LucideIcons.zoomIn;
  static const IconData zoomOut = LucideIcons.zoomOut;
  static const IconData zoomReset = LucideIcons.scan;
  static const IconData keyboard = LucideIcons.keyboard;
  static const IconData bookmarkOn = LucideIcons.bookmark;
  static const IconData bookmarkOff = LucideIcons.bookmarkOff;

  // Appearance
  static const IconData animation = Icons.animation_sharp;
  static const IconData outline = LucideIcons.squareDashed;
  static const IconData theme = LucideIcons.palette;
  static const IconData systemTheme = LucideIcons.sunMoon;
  static const IconData lightTheme = LucideIcons.sun;
  static const IconData darkTheme = LucideIcons.moon;
  static const IconData blackTheme = LucideIcons.moonStar;

  // Navigation
  static const IconData play = Icons.play_arrow_rounded;
  static const IconData read = LucideIcons.bookOpen;
  static const IconData home = LucideIcons.home;
  static const IconData library = LucideIcons.library;
  static const IconData navbar = LucideIcons.ellipsis;
  static const IconData header = LucideIcons.listPlus;
  static const IconData expandPanel = LucideIcons.panelLeftOpen;
  static const IconData collapsePanel = LucideIcons.panelLeftClose;
  static const IconData chevronRight = LucideIcons.chevronRightDir;
  static const IconData chevronLeft = LucideIcons.chevronLeftDir;
  static const IconData arrowBack = LucideIcons.arrowLeftDir;
  static const IconData search = LucideIcons.search;
  static const IconData filter = LucideIcons.listFilter;
  static const IconData contextMenu = LucideIcons.ellipsisVertical;
  static const IconData dragHandle = LucideIcons.gripHorizontal;

  // Sorting
  static const IconData ascending = LucideIcons.arrowDownNarrowWide;
  static const IconData descending = LucideIcons.arrowDownWideNarrow;

  // Library entities
  static const IconData series = LucideIcons.list;
  static const IconData chapter = LucideIcons.fileText;
  static const IconData volume = LucideIcons.book;
  static const IconData collection = LucideIcons.layoutGrid;
  static const IconData readingList = LucideIcons.layoutList;
  static const IconData book = LucideIcons.bookText;
  static const IconData comic = LucideIcons.bookOpen;
  static const IconData image = LucideIcons.image;
  static const IconData grid = LucideIcons.layoutGrid;
  static const IconData list = LucideIcons.stretchHorizontal;

  // Book metadata
  static const IconData metadata = LucideIcons.fileBracesCorner;
  static const IconData person = LucideIcons.user;
  static const IconData tag = LucideIcons.tag;
  static const IconData publicationStatus = LucideIcons.activity;
  static const IconData wordCount = LucideIcons.fileText;
  static const IconData pageCount = LucideIcons.fileStack;
  static const IconData releaseYear = LucideIcons.calendar;
  static const IconData readTime = LucideIcons.clock;
  static const IconData coverPlaceholder = LucideIcons.image;
  static const IconData tableOfContents = LucideIcons.tableOfContents;

  // Formats
  static const IconData epubFormat = LucideIcons.bookText;
  static const IconData archiveFormat = LucideIcons.fileArchive;
  static const IconData imageFormat = LucideIcons.images;
  static const IconData pdfFormat = LucideIcons.fileText;
  static const IconData unknownFormat = LucideIcons.fileQuestionMark;

  // Actions
  static const IconData wantToRead = LucideIcons.star;
  static const IconData removeWantToRead = LucideIcons.starOff;
  static const IconData markRead = LucideIcons.bookCheck;
  static const IconData markUnread = LucideIcons.bookX;
  static const IconData download = LucideIcons.download;
  static const IconData downloading = LucideIcons.refreshCw;
  static const IconData queued = LucideIcons.hourglass;
  static const IconData refreshCovers = LucideIcons.imageDown;
  static const IconData refresh = LucideIcons.refreshCw;
  static const IconData copy = LucideIcons.copy;
  static const IconData trash = LucideIcons.trash;
  static const IconData edit = LucideIcons.pencil;
  static const IconData remove = LucideIcons.x;
  static const IconData minus = LucideIcons.minus;
  static const IconData add = LucideIcons.plus;
  static const IconData save = LucideIcons.save;
  static const IconData reset = LucideIcons.rotateCcw;
  static const IconData retry = LucideIcons.rotateCcw;
  static const IconData clearCovers = LucideIcons.imageOff;
  static const IconData clearDownloads = Icons.file_download_off;
  static const IconData coverDownload = LucideIcons.imageDown;
  static const IconData reclaimSpace = LucideIcons.databaseZap;

  // Status/feedback
  static const IconData close = LucideIcons.x;
  static const IconData clear = LucideIcons.x;
  static const IconData cancel = LucideIcons.x;
  static const IconData check = LucideIcons.check;
  static const IconData info = LucideIcons.info;
  static const IconData debug = LucideIcons.bug;
  static const IconData warning = LucideIcons.alertTriangle;
  static const IconData error = LucideIcons.circleX;
  static const IconData imageError = LucideIcons.imageOff;
  static const IconData fatal = LucideIcons.bomb;
  static const IconData alert = LucideIcons.triangleAlert;
  static const IconData noConnection = LucideIcons.wifiOff;
  static const IconData missingUser = LucideIcons.userLock;
  static const IconData visible = LucideIcons.eye;
  static const IconData hidden = LucideIcons.eyeOff;

  // Settings/account
  static const IconData settings = LucideIcons.settings;
  static const IconData server = LucideIcons.server;
  static const IconData userPlus = LucideIcons.userPlus;
  static const IconData switchAccount = LucideIcons.arrowRightLeft;
  static const IconData readerSettings = LucideIcons.slidersHorizontal;
  static const IconData analytics = LucideIcons.barChart2;
  static const IconData logs = LucideIcons.logs;
  static const IconData language = LucideIcons.languages;
  static const IconData directionality = LucideIcons.globeCode;
  static const IconData unlockedOrientation = LucideIcons.rotateCwSquare;
  static const IconData landscape = LucideIcons.rectangleHorizontal;
  static const IconData portrait = LucideIcons.rectangleVertical;
  static const IconData ignoreCertificateValidation = LucideIcons.shieldOff;
  static const IconData invalidCertificate = LucideIcons.shieldAlert;
}
