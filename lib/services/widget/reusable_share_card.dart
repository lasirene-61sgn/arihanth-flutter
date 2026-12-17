import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:arianth/app_color/app_color.dart';
import 'package:arianth/services/widget/pdf_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdfx/pdfx.dart';
import 'package:internet_file/internet_file.dart';
import 'package:arianth/services/pdf/pdf_redaction_service.dart';
import 'dart:async';
import 'package:arianth/services/widget/universal_share_bottom_sheet.dart';

Future<Uint8List?> _downloadImageBytes(String url) async {
  try {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode == 200) {
      final bytes = await response.fold<List<int>>([], (prev, chunk) => prev..addAll(chunk));
      return Uint8List.fromList(bytes);
    }
  } catch (e) {
    debugPrint('Failed to download image bytes ($url): $e');
  }
  return null;
}

Future<Size?> _resolveImageSize(ImageProvider provider) {
  final completer = Completer<Size?>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo info, bool _) {
      completer.complete(
        Size(info.image.width.toDouble(), info.image.height.toDouble()),
      );
      stream.removeListener(listener);
    },
    onError: (dynamic exception, StackTrace? stackTrace) {
      completer.complete(null);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return completer.future.timeout(
    const Duration(seconds: 4),
    onTimeout: () {
      stream.removeListener(listener);
      return null;
    },
  );
}

class ShareCardItem {
  final String? imageUrl;
  final String? title;
  final String? bpCode;
  final String? productCode;
  final String? category;
  final String? subtitle;
  final String? quantity;
  final String? weight;
  final String? size;
  final String? type;
  final String? narration;
  final String? orderNote;
  final String? refNo;
  final String? dueDate;
  final String? orderDate;
  final String? gramsDetail;
  final String? stone;
  final String? enamel;
  final String? hallmark;
  final String? rodium;
  final String? hook;
  final String? openClose;
  final String? workOrderNumber;
  final String? stockOrderNumber;
  final String? screwName;
  final bool isPdf;
  final bool isLocked;
  final bool showWatermark;
  final bool enableRedaction;
  final Uint8List? imageBytes;
  final double? imageWidth;
  final double? imageHeight;

  const ShareCardItem({
    this.imageUrl,
    this.title,
    this.bpCode,
    this.productCode,
    this.category,
    this.subtitle,
    this.quantity,
    this.type,
    this.weight,
    this.size,
    this.narration,
    this.orderNote,
    this.refNo,
    this.dueDate,
    this.orderDate,
    this.gramsDetail,
    this.stone,
    this.enamel,
    this.hallmark,
    this.rodium,
    this.hook,
    this.openClose,
    this.workOrderNumber,
    this.stockOrderNumber,
    this.screwName,
    this.isPdf = false,
    this.isLocked = false,
    this.showWatermark = false,
    this.enableRedaction = true,
    this.imageBytes,
    this.imageWidth,
    this.imageHeight,
  });
}

extension ShareCardItemExtension on ShareCardItem {
  ShareCardItem copyWith({
    Uint8List? imageBytes,
    double? imageWidth,
    double? imageHeight,
  }) {
    return ShareCardItem(
      imageUrl: imageUrl,
      title: title,
      bpCode: bpCode,
      productCode: productCode,
      category: category,
      subtitle: subtitle,
      quantity: quantity,
      type: type,
      weight: weight,
      size: size,
      narration: narration,
      orderNote: orderNote,
      refNo: refNo,
      dueDate: dueDate,
      orderDate: orderDate,
      gramsDetail: gramsDetail,
      stone: stone,
      enamel: enamel,
      hallmark: hallmark,
      rodium: rodium,
      hook: hook,
      openClose: openClose,
      workOrderNumber: workOrderNumber,
      stockOrderNumber: stockOrderNumber,
      screwName: screwName,
      isPdf: isPdf,
      isLocked: isLocked,
      showWatermark: showWatermark,
      enableRedaction: enableRedaction,
      imageBytes: imageBytes ?? this.imageBytes,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
    );
  }
}

/// ─────────────────────────────────────────────────────────────────────────────
/// Call [ShareCardService.share] from anywhere to:
///   1. Render a 300×500 white share card off-screen
///   2. Capture it as a high-res PNG
///   3. Open the native share sheet (user picks WhatsApp, mail, etc.)
/// ─────────────────────────────────────────────────────────────────────────────
class ShareCardService {
  ShareCardService._();

  /// Default share entry point for all screens.
  /// Shows the bottom sheet with:
  ///   - Share via WhatsApp
  ///   - Share to App Chat
  static Future<void> share(
    BuildContext context,
    ShareCardItem item, {
    String title = 'Share Item',
  }) async {
    await UniversalShareOptionsBottomSheet.show(
      context: context,
      shareItems: [item],
      title: title,
    );
  }

  /// Default bulk share entry point for all screens.
  /// Shows the bottom sheet with:
  ///   - Share via WhatsApp
  ///   - Share to App Chat
  static Future<void> shareMultiple(
    BuildContext context,
    List<ShareCardItem> items, {
    String title = 'Share Items',
  }) async {
    await UniversalShareOptionsBottomSheet.show(
      context: context,
      shareItems: items,
      title: title,
    );
  }

  /// Direct WhatsApp / system share sheet for a single item (used when user selects WhatsApp).
  static Future<void> shareDirect(
    BuildContext context,
    ShareCardItem item,
  ) async {
    OverlayEntry? entry;
    try {
      // 0. Pre-render PDF if needed
      if (item.isPdf && item.imageUrl != null && item.imageBytes == null) {
        final pdfBytes = await _renderPdfToImage(item.imageUrl!, item.enableRedaction);
        if (pdfBytes != null) {
          item = item.copyWith(imageBytes: pdfBytes);
        }
      }

      // 1. Pre-cache and resolve real native image dimensions
      if (item.imageBytes != null) {
        final size = await _resolveImageSize(MemoryImage(item.imageBytes!));
        if (size != null && size.width > 0 && size.height > 0) {
          item = item.copyWith(imageWidth: size.width, imageHeight: size.height);
        }
      } else if (item.imageUrl != null && item.imageUrl!.isNotEmpty && !item.isPdf) {
        final netProvider = NetworkImage(item.imageUrl!);
        await precacheImage(netProvider, context);
        final size = await _resolveImageSize(netProvider);
        if (size != null && size.width > 0 && size.height > 0) {
          item = item.copyWith(imageWidth: size.width, imageHeight: size.height);
        }
      }

      // 2. Insert off-screen share card widget
      final shareKey = GlobalKey();
      entry = OverlayEntry(
        builder: (_) => Positioned(
          left: -9999,
          top: -9999,
          child: Material(
            color: Colors.transparent,
            child: RepaintBoundary(
              key: shareKey,
              child: _ShareCardWidget(item: item),
            ),
          ),
        ),
      );
      final overlay = Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.of(context);
      overlay.insert(entry);

      // 3. Render the widget to an image
      await Future.delayed(const Duration(milliseconds: 2000));

      // 4. Capture PNG at 1:1 native pixel quality
      final boundary = shareKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;

      final ui.Image img = await boundary.toImage(pixelRatio: 1.0);
      final ByteData? byteData =
          await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      // 5. Save to temp file
      final tempDir = await getTemporaryDirectory();
      final filePath =
          '${tempDir.path}/share_${DateTime.now().millisecondsSinceEpoch}.png';
      await File(filePath).writeAsBytes(byteData.buffer.asUint8List());

      // 6. Open system share sheet
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(filePath, mimeType: 'image/png')],
          subject: item.title ?? 'Share',
        ),
      );
    } catch (e) {
      debugPrint('ShareCardService error: $e');
    } finally {
      entry?.remove();
    }
  }

  /// Direct WhatsApp / system share sheet for multiple items.
  static Future<void> shareMultipleDirect(
    BuildContext context,
    List<ShareCardItem> items,
  ) async {
    if (items.isEmpty) return;
    OverlayEntry? entry;
    try {
      // 0. Pre-render PDFs & resolve native image sizes
      List<ShareCardItem> updatedItems = [];
      for (var item in items) {
        if (item.isPdf && item.imageUrl != null && item.imageBytes == null) {
          final pdfBytes = await _renderPdfToImage(item.imageUrl!, item.enableRedaction);
          if (pdfBytes != null) {
            item = item.copyWith(imageBytes: pdfBytes);
          }
        }

        if (item.imageBytes != null) {
          final size = await _resolveImageSize(MemoryImage(item.imageBytes!));
          if (size != null && size.width > 0 && size.height > 0) {
            item = item.copyWith(imageWidth: size.width, imageHeight: size.height);
          }
        } else if (item.imageUrl != null && item.imageUrl!.isNotEmpty && !item.isPdf) {
          try {
            final netProvider = NetworkImage(item.imageUrl!);
            // Resolve image size directly without waiting long on precache
            final size = await _resolveImageSize(netProvider);
            if (size != null && size.width > 0 && size.height > 0) {
              item = item.copyWith(imageWidth: size.width, imageHeight: size.height);
            }
          } catch (e) {
            debugPrint('Failed to resolve image size: ${item.imageUrl}');
          }
        }
        updatedItems.add(item);
      }
      items = updatedItems;

      // 1. Insert off-screen share card widget
      final List<GlobalKey> keys = List.generate(items.length, (i) => GlobalKey());
      entry = OverlayEntry(
        builder: (_) => Positioned(
          left: -9999,
          top: -9999,
          child: Material(
            color: Colors.transparent,
            child: SingleChildScrollView(
              child: Column(
                children: List.generate(items.length, (i) {
                  return RepaintBoundary(
                    key: keys[i],
                    child: _ShareCardWidget(item: items[i]),
                  );
                }),
              ),
            ),
          ),
        ),
      );
      final overlay = Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.of(context);
      overlay.insert(entry);

      // 2. Render the widget to an image (bytes are already in memory, 350ms is plenty)
      await Future.delayed(const Duration(milliseconds: 350));

      final tempDir = await getTemporaryDirectory();
      List<XFile> xFiles = [];

      for (int i = 0; i < items.length; i++) {
        final boundary = keys[i].currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary == null) continue;

        try {
          final ui.Image img = await boundary.toImage(pixelRatio: 1.0);
          final ByteData? byteData = await img.toByteData(format: ui.ImageByteFormat.png);
          if (byteData != null) {
            final filePath = '${tempDir.path}/share_${DateTime.now().millisecondsSinceEpoch}_$i.png';
            await File(filePath).writeAsBytes(byteData.buffer.asUint8List());
            xFiles.add(XFile(filePath, mimeType: 'image/png'));
          }
        } catch (e) {
          debugPrint('Error capturing image $i: $e');
        }
      }

      // 3. Open system share sheet
      if (xFiles.isNotEmpty) {
        await SharePlus.instance.share(
          ShareParams(
            files: xFiles,
            subject: items.first.title ?? 'Share',
          ),
        );
      }
    } catch (e) {
      debugPrint('ShareCardService _shareMultiple error: $e');
    } finally {
      entry?.remove();
    }
  }

  static Future<Uint8List?> _renderPdfToImage(String url, bool enableRedaction) async {
    try {
      final Uint8List bytes = await InternetFile.get(url);
      final document = await PdfDocument.openData(bytes);
      final page = await document.getPage(1);
      final pageImage = await page.render(
        width: page.width * 2,
        height: page.height * 2,
        format: PdfPageImageFormat.png,
      );

      Uint8List? finalBytes = pageImage?.bytes;

      if (finalBytes != null && enableRedaction) {
        finalBytes = await PdfRedactionService.redactImage(
          finalBytes,
          [],
          redactAll: true,
        );
      }

      await page.close();
      await document.close();
      return finalBytes;
    } catch (e) {
      debugPrint('Error rendering PDF to image: $e');
      return null;
    }
  }

  static Future<List<XFile>> captureCardFiles(
    BuildContext context,
    List<ShareCardItem> items, {
    void Function(int completed, int total)? onProgress,
  }) async {
    if (items.isEmpty) return [];
    OverlayEntry? entry;
    try {
      // 0. Pre-render PDFs and download network images in parallel so all bytes are ready
      final updatedItems = await Future.wait(items.map((item) async {
        if (item.isPdf && item.imageUrl != null && item.imageBytes == null) {
          final pdfBytes = await _renderPdfToImage(item.imageUrl!, item.enableRedaction);
          if (pdfBytes != null) {
            item = item.copyWith(imageBytes: pdfBytes);
          }
        } else if (item.imageBytes == null &&
            item.imageUrl != null &&
            item.imageUrl!.isNotEmpty &&
            !item.isPdf) {
          final bytes = await _downloadImageBytes(item.imageUrl!);
          if (bytes != null && bytes.isNotEmpty) {
            item = item.copyWith(imageBytes: bytes);
          }
        }

        if (item.imageBytes != null) {
          final size = await _resolveImageSize(MemoryImage(item.imageBytes!));
          if (size != null && size.width > 0 && size.height > 0) {
            item = item.copyWith(imageWidth: size.width, imageHeight: size.height);
          }
        }
        return item;
      }));
      items = updatedItems;

      // 1. Insert off-screen share card widget
      final List<GlobalKey> keys = List.generate(items.length, (i) => GlobalKey());
      entry = OverlayEntry(
        builder: (_) => Positioned(
          left: -9999,
          top: -9999,
          child: Material(
            color: Colors.transparent,
            child: SingleChildScrollView(
              child: Column(
                children: List.generate(items.length, (i) {
                  return RepaintBoundary(
                    key: keys[i],
                    child: _ShareCardWidget(item: items[i]),
                  );
                }),
              ),
            ),
          ),
        ),
      );
      final overlay = Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.of(context);
      overlay.insert(entry);

      // 2. Render the widget to an image (bytes are already in memory, 350ms is plenty)
      await Future.delayed(const Duration(milliseconds: 350));

      final tempDir = await getTemporaryDirectory();
      List<XFile> xFiles = [];

      for (int i = 0; i < items.length; i++) {
        final boundary = keys[i].currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary != null) {
          try {
            final ui.Image img = await boundary.toImage(pixelRatio: 1.0);
            final ByteData? byteData = await img.toByteData(format: ui.ImageByteFormat.png);
            if (byteData != null) {
              final filePath = '${tempDir.path}/share_${DateTime.now().millisecondsSinceEpoch}_$i.png';
              await File(filePath).writeAsBytes(byteData.buffer.asUint8List());
              xFiles.add(XFile(filePath, mimeType: 'image/png'));
            }
          } catch (e) {
            debugPrint('Error capturing card file $i: $e');
          }
        }
        onProgress?.call(i + 1, items.length);
      }
      return xFiles;
    } catch (e) {
      debugPrint('ShareCardService captureCardFiles error: $e');
      return [];
    } finally {
      entry?.remove();
    }
  }
}

/// ─────────────────────────────────────────────────────────────────────────────
/// Dynamic Share Card Widget: Renders at 1:1 real image dimensions,
/// preserving 100% original image quality without downsizing, with extra
/// space added solely for the text details below.
/// ─────────────────────────────────────────────────────────────────────────────
class _ShareCardWidget extends StatelessWidget {
  final ShareCardItem item;
  const _ShareCardWidget({required this.item});

  @override
  Widget build(BuildContext context) {
    final hasImage = item.imageUrl != null && item.imageUrl!.isNotEmpty;

    // Cap cardWidth at 1200px so bulk sharing is fast and lightweight on iOS & Android
    final double rawWidth = (item.imageWidth != null && item.imageWidth! > 0)
        ? item.imageWidth!
        : 800.0;
    final double cardWidth = rawWidth > 1200.0 ? 1200.0 : rawWidth;
    final double? naturalHeight = (item.imageHeight != null && item.imageHeight! > 0)
        ? (item.imageHeight! * (cardWidth / rawWidth))
        : null;

    // Scale font size and padding proportionately so text looks crisp and balanced at any resolution
    final double scaleRatio = (cardWidth / 400.0).clamp(1.0, 3.5);
    final double fontSize = (30.0 * scaleRatio).clamp(28.0, 76.0);
    final double horizontalPadding = (16.0 * scaleRatio).clamp(16.0, 48.0);
    final double verticalPadding = (18.0 * scaleRatio).clamp(18.0, 50.0);
    final double logoSize = (80.0 * scaleRatio).clamp(70.0, 160.0);

    // Build the pipe-separated details string
    final details = <String>[];
    if (item.workOrderNumber != null && item.workOrderNumber!.isNotEmpty) details.add('Work Order No: ${item.workOrderNumber}');
    if (item.stockOrderNumber != null && item.stockOrderNumber!.isNotEmpty) details.add('Stock Order No: ${item.stockOrderNumber}');
    if (item.productCode != null && item.productCode!.isNotEmpty) details.add('PO#: ${item.productCode}');
    if (item.refNo != null && item.refNo!.isNotEmpty) details.add('Ref No: ${item.refNo}');
    if (item.category != null && item.category!.isNotEmpty) details.add('Category Name: ${item.category}');
    if (item.quantity != null && item.quantity!.isNotEmpty) details.add('Quantity: ${item.quantity}');
    if (item.type != null && item.type!.isNotEmpty) details.add('Type: ${item.type}');
    if (item.weight != null && item.weight!.isNotEmpty) details.add('Weight: ${item.weight}');
    if (item.size != null && item.size!.isNotEmpty) details.add('Size: ${item.size}');
    if (item.bpCode != null && item.bpCode!.isNotEmpty) details.add('BP Code: ${item.bpCode}');
    if (item.dueDate != null && item.dueDate!.isNotEmpty) details.add('Due: ${item.dueDate}');
    if (item.orderDate != null && item.orderDate!.isNotEmpty) details.add('Order Date: ${item.orderDate}');
    if (item.screwName != null && item.screwName!.isNotEmpty) details.add('Screw: ${item.screwName}');
    if (item.gramsDetail != null && item.gramsDetail!.isNotEmpty) details.add('Grams Detail:\n${item.gramsDetail}');
    if (item.narration != null && item.narration!.isNotEmpty) details.add('Item Note: ${item.narration}');
    if (item.orderNote != null && item.orderNote!.isNotEmpty) details.add('Order Note: ${item.orderNote}');
    // Show these fields only if the value is "yes"
    if (item.stone?.toLowerCase() == 'yes') details.add('Stone: Yes');
    if (item.enamel?.toLowerCase() == 'yes') details.add('Enamel: Yes');
    if (item.hallmark?.toLowerCase() == 'yes') details.add('Hallmark: Yes');
    if (item.rodium?.toLowerCase() == 'yes') details.add('Rodium: Yes');
    if (item.hook?.toLowerCase() == 'yes') details.add('Hook: Yes');
    if (item.openClose != null && item.openClose!.isNotEmpty && item.openClose?.toLowerCase() != 'no' && item.openClose?.toLowerCase() != 'null') details.add('Open/Close: ${item.openClose}');

    final detailsString = details.join(' | ');

    return SizedBox(
      width: cardWidth,
      child: Container(
        decoration: const BoxDecoration(color: Colors.white),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Image Section (Real 1:1 size) ─────────────────────────────
            if (item.imageBytes != null || hasImage)
              item.isPdf
                  ? (item.imageBytes != null
                      ? Image.memory(
                          item.imageBytes!,
                          width: cardWidth,
                          height: naturalHeight,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                        )
                      : _pdfPlaceholder())
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        ImageFiltered(
                          imageFilter: item.isLocked
                              ? ui.ImageFilter.blur(sigmaX: 5.0, sigmaY: 5.0)
                              : ui.ImageFilter.blur(sigmaX: 0.0, sigmaY: 0.0),
                          child: item.imageBytes != null
                              ? Image.memory(
                                  item.imageBytes!,
                                  width: cardWidth,
                                  height: naturalHeight,
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.high,
                                )
                              : Image.network(
                                  item.imageUrl!,
                                  width: cardWidth,
                                  height: naturalHeight,
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.high,
                                  errorBuilder: (_, __, ___) => _placeholder(),
                                ),
                        ),
                        if (item.showWatermark)
                          Image.asset(
                            'assets/image/tara_logo_color.jpeg',
                            width: logoSize,
                            height: logoSize,
                            fit: BoxFit.contain,
                          ),
                      ],
                    ),
            if (item.imageBytes == null && !hasImage) _placeholder(),

            // ── Extra Details Section Below Image ─────────────────────────
            if (item.workOrderNumber != null && item.workOrderNumber!.isNotEmpty)
              _buildWorkOrderTable(cardWidth, scaleRatio, horizontalPadding, verticalPadding)
            else if (item.productCode != null &&
                item.productCode!.isNotEmpty &&
                (item.stockOrderNumber == null || item.stockOrderNumber!.isEmpty))
              _buildPurchaseOrderCard(cardWidth, scaleRatio, horizontalPadding, verticalPadding)
            else
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: verticalPadding,
                ),
                child: Text(
                  detailsString,
                  style: TextStyle(
                    color: Colors.black,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w400,
                    height: 1.4,
                  ),
                ),
              ),
            SizedBox(height: 10 * scaleRatio),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkOrderTable(
    double cardWidth,
    double scaleRatio,
    double horizontalPadding,
    double verticalPadding,
  ) {
    final double tableFontSize = (cardWidth * 0.024).clamp(14.0, 80.0);
    final double cellPadH = (cardWidth * 0.012).clamp(5.0, 28.0);
    final double cellPadV = (cardWidth * 0.010).clamp(4.0, 22.0);
    final double borderWidth = (cardWidth * 0.002).clamp(1.0, 4.0);
    final Color gridColor = Colors.grey.shade400;

    final labelStyle = TextStyle(
      color: Colors.black,
      fontSize: tableFontSize,
      fontWeight: FontWeight.w700,
    );
    final valueStyle = TextStyle(
      color: Colors.black,
      fontSize: tableFontSize,
      fontWeight: FontWeight.w400,
    );

    Widget cell(String text, {bool isLabel = false, TextAlign align = TextAlign.left}) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: cellPadH, vertical: cellPadV),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: align == TextAlign.right ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            text,
            maxLines: 1,
            textAlign: align,
            style: isLabel ? labelStyle : valueStyle,
          ),
        ),
      );
    }

    // Collect all non-empty key-value pairs using the original logic
    final pairs = <MapEntry<String, String>>[];
    void addIfPresent(String label, String? value) {
      if (value != null && value.isNotEmpty) {
        pairs.add(MapEntry(label, value));
      }
    }

    addIfPresent('Work Order', item.workOrderNumber);
    final qtyParts = <String>[
      if (item.quantity != null && item.quantity!.isNotEmpty) item.quantity!,
      if (item.type != null && item.type!.isNotEmpty) item.type!,
    ];
    if (qtyParts.isNotEmpty) {
      pairs.add(MapEntry('Qty', qtyParts.join('/')));
    }
    addIfPresent('Category', item.category);
    addIfPresent('Weight', item.weight);
    addIfPresent('Size', item.size);
    addIfPresent('Stock Order No', item.stockOrderNumber);
    addIfPresent('PO#', item.productCode);
    addIfPresent('Ref No', item.refNo);
    addIfPresent('BP Code', item.bpCode);
    addIfPresent('Due', item.dueDate);
    addIfPresent('Order Date', item.orderDate);
    addIfPresent('Screw', item.screwName);
    addIfPresent('Grams Detail', item.gramsDetail);
    if (item.stone?.toLowerCase() == 'yes') pairs.add(const MapEntry('Stone', 'Yes'));
    if (item.enamel?.toLowerCase() == 'yes') pairs.add(const MapEntry('Enamel', 'Yes'));
    if (item.hallmark?.toLowerCase() == 'yes') pairs.add(const MapEntry('Hallmark', 'Yes'));
    if (item.rodium?.toLowerCase() == 'yes') pairs.add(const MapEntry('Rodium', 'Yes'));
    if (item.hook?.toLowerCase() == 'yes') pairs.add(const MapEntry('Hook', 'Yes'));
    if (item.openClose != null &&
        item.openClose!.isNotEmpty &&
        item.openClose?.toLowerCase() != 'no' &&
        item.openClose?.toLowerCase() != 'null') {
      pairs.add(MapEntry('Open/Close', item.openClose!));
    }

    final rows = <TableRow>[];
    for (int i = 0; i < pairs.length; i += 2) {
      final left = pairs[i];
      final right = (i + 1 < pairs.length) ? pairs[i + 1] : null;
      rows.add(
        TableRow(
          children: [
            cell(left.key, isLabel: true),
            cell(left.value),
            cell(right?.key ?? '', isLabel: true),
            cell(right?.value ?? '', align: TextAlign.right),
          ],
        ),
      );
    }

    final narrationParts = <String>[];
    if (item.narration != null && item.narration!.isNotEmpty) {
      narrationParts.add(item.narration!);
    }
    if (item.orderNote != null && item.orderNote!.isNotEmpty) {
      narrationParts.add('Order Note: ${item.orderNote!}');
    }
    final narrationText = narrationParts.join('\n');

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: verticalPadding * 0.75,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Table(
            border: TableBorder.all(color: gridColor, width: borderWidth),
            columnWidths: const {
              0: FlexColumnWidth(1.35),
              1: FlexColumnWidth(1.15),
              2: FlexColumnWidth(0.95),
              3: FlexColumnWidth(0.85),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: rows,
          ),
          if (narrationText.isNotEmpty)
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.black, width: borderWidth * 1.4),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 135,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: cellPadH, vertical: cellPadV),
                        decoration: BoxDecoration(
                          border: Border(
                            right: BorderSide(color: Colors.black, width: borderWidth * 1.4),
                          ),
                        ),
                        alignment: Alignment.centerLeft,
                        child: Text('Item Narration', style: labelStyle),
                      ),
                    ),
                    Expanded(
                      flex: 295,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: cellPadH, vertical: cellPadV),
                        child: Center(
                          child: Text(
                            narrationText,
                            textAlign: TextAlign.center,
                            style: valueStyle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPurchaseOrderCard(
    double cardWidth,
    double scaleRatio,
    double horizontalPadding,
    double verticalPadding,
  ) {
    final double titleFont = (cardWidth * 0.032).clamp(16.0, 44.0);
    final double bodyFont = (cardWidth * 0.028).clamp(14.0, 38.0);
    final double smallFont = (cardWidth * 0.023).clamp(12.0, 32.0);
    final double pad = (cardWidth * 0.025).clamp(12.0, 32.0);
    final double radius = (cardWidth * 0.022).clamp(10.0, 28.0);

    final gramsLines = (item.gramsDetail ?? '')
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    // Compute total qty & total weight from gramsLines if item.quantity / item.weight are not passed
    String? displayQty = (item.quantity != null && item.quantity!.isNotEmpty) ? item.quantity : null;
    String? displayWeight = (item.weight != null && item.weight!.isNotEmpty) ? item.weight : null;

    if ((displayQty == null || displayWeight == null) && gramsLines.isNotEmpty) {
      int totalQty = 0;
      double totalWt = 0;
      for (final line in gramsLines) {
        final qtyMatch = RegExp(r'\(x(\d+)\)', caseSensitive: false).firstMatch(line);
        if (qtyMatch != null) {
          totalQty += int.tryParse(qtyMatch.group(1) ?? '0') ?? 0;
        }
        final wtMatch = RegExp(r'=\s*([\d.]+)').firstMatch(line);
        if (wtMatch != null) {
          totalWt += double.tryParse(wtMatch.group(1) ?? '0') ?? 0;
        }
      }
      if (displayQty == null && totalQty > 0) displayQty = '$totalQty';
      if (displayWeight == null && totalWt > 0) {
        displayWeight = totalWt == totalWt.roundToDouble()
            ? '${totalWt.toInt()} grams'
            : '${totalWt.toStringAsFixed(2)} grams';
      }
    }

    final noteParts = <String>[
      if (item.narration != null && item.narration!.isNotEmpty) item.narration!,
      if (item.orderNote != null && item.orderNote!.isNotEmpty) item.orderNote!,
    ];
    final noteText = noteParts.join(' | ');

    return Container(
      width: cardWidth,
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: AppColor.primary.withValues(alpha: 0.05),
        border: Border(
          top: BorderSide(color: AppColor.primary.withValues(alpha: 0.25), width: 2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header: PO# badge on left, Category on right (below image, never on image)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: pad * 0.7, vertical: pad * 0.35),
                decoration: BoxDecoration(
                  color: AppColor.primary,
                  borderRadius: BorderRadius.circular(radius * 1.5),
                ),
                child: Text(
                  'PO#: ${item.productCode ?? ''}',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: smallFont,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (item.category != null &&
                  item.category!.trim().isNotEmpty &&
                  item.category!.trim().toUpperCase() != 'N/A' &&
                  item.category!.trim().toLowerCase() != 'null')
                Flexible(
                  child: Container(
                    margin: EdgeInsets.only(left: pad * 0.5),
                    padding: EdgeInsets.symmetric(horizontal: pad * 0.7, vertical: pad * 0.35),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(radius * 0.7),
                      border: Border.all(color: AppColor.primary.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      item.category!.trim(),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColor.primary,
                        fontSize: smallFont,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          // Due Date Banner + Qty/Weight on the same row outside the box
          if ((item.dueDate != null && item.dueDate!.isNotEmpty) ||
              displayQty != null ||
              displayWeight != null) ...[
            SizedBox(height: pad * 0.7),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (item.dueDate != null && item.dueDate!.isNotEmpty)
                  Flexible(
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: pad * 0.7, vertical: pad * 0.5),
                      decoration: BoxDecoration(
                        color: AppColor.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(radius * 0.8),
                        border: Border.all(color: AppColor.primary.withValues(alpha: 0.4), width: 1.5),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'DUE DATE ',
                              style: TextStyle(
                                color: AppColor.primary,
                                fontSize: smallFont,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                            Text(
                              item.dueDate!,
                              style: TextStyle(
                                color: Colors.black87,
                                fontSize: titleFont,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: pad * 0.4),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (displayQty != null || displayWeight != null) ...[
                  if (item.dueDate != null && item.dueDate!.isNotEmpty)
                    SizedBox(width: pad * 0.45),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: pad * 0.7, vertical: pad * 0.55),
                    decoration: BoxDecoration(
                      color: AppColor.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(radius * 0.8),
                      border: Border.all(color: AppColor.primary.withValues(alpha: 0.4), width: 1.5),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        [
                          if (displayQty != null) '$displayQty qty',
                          if (displayWeight != null)
                            displayWeight.toLowerCase().contains('gram') ||
                                    displayWeight.toLowerCase().endsWith('g')
                                ? displayWeight
                                : '$displayWeight grams',
                        ].join(' * '),
                        style: TextStyle(
                          color: Colors.black87,
                          fontSize: titleFont,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],

          // Grams Breakdown
          if (gramsLines.isNotEmpty) ...[
            SizedBox(height: pad * 0.6),
            for (int i = 0; i < (gramsLines.length + 1) ~/ 2; i++) ...[
              Container(
                margin: EdgeInsets.only(bottom: pad * 0.35),
                padding: EdgeInsets.symmetric(horizontal: pad * 0.6, vertical: pad * 0.45),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(radius * 0.6),
                  border: Border.all(color: AppColor.primary.withValues(alpha: 0.2)),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              width: bodyFont * 0.36,
                              height: bodyFont * 0.36,
                              decoration: const BoxDecoration(
                                color: AppColor.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            SizedBox(width: pad * 0.4),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  gramsLines[i],
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: Colors.black87,
                                    fontSize: bodyFont * 0.92,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (i + ((gramsLines.length + 1) ~/ 2) < gramsLines.length) ...[
                        Container(
                          width: 1.5,
                          margin: EdgeInsets.symmetric(horizontal: pad * 0.45),
                          color: AppColor.primary.withValues(alpha: 0.3),
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                width: bodyFont * 0.36,
                                height: bodyFont * 0.36,
                                decoration: const BoxDecoration(
                                  color: AppColor.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              SizedBox(width: pad * 0.4),
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    gramsLines[i + ((gramsLines.length + 1) ~/ 2)],
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: Colors.black87,
                                      fontSize: bodyFont * 0.92,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else
                        const Expanded(child: SizedBox.shrink()),
                    ],
                  ),
                ),
              ),
            ],
          ],

          // Item Note
          if (noteText.isNotEmpty) ...[
            SizedBox(height: pad * 0.5),
            Container(
              padding: EdgeInsets.symmetric(horizontal: pad * 0.7, vertical: pad * 0.55),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(radius * 0.6),
                border: Border.all(color: AppColor.primary, width: 1.5),
              ),
              child: RichText(
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: 'ITEM NOTE: ',
                      style: TextStyle(
                        color: AppColor.primary,
                        fontSize: smallFont,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    TextSpan(
                      text: noteText,
                      style: TextStyle(
                        color: Colors.black87,
                        fontSize: smallFont,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _placeholder() => Container(
    color: Colors.grey.shade100,
    child: const Center(
      child: Icon(Icons.image_outlined, size: 60, color: Colors.grey),
    ),
  );

  Widget _pdfPlaceholder() => PdfThumbnail(
    url: item.imageUrl!,
    fit: BoxFit.contain,
    enableRedaction: item.enableRedaction,
  );

  Widget _smallNote(String text) {
    return Text(
      text,
      style: const TextStyle(color: Colors.black54, fontSize: 10, fontWeight: FontWeight.w500),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _codeBadge({
    required String label,
    required String value,
    required Color bg,
    required Color border,
    required Color text,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border, width: 1),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
            fontSize: 10, color: text, fontWeight: FontWeight.bold),
      ),
    );
  }
}
