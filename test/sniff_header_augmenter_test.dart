import 'package:flutter_test/flutter_test.dart';
import 'package:litedl/features/browser/sniff_header_augmenter.dart';

void main() {
  test('header names are matched case-insensitively and explicit values win', () {
    final merged = SniffHeaderAugmenter.mergeMissingHeaders(
      existing: const {
        'referer': 'https://frame.example/page',
        'cookie': 'sid=frame',
        'user-agent': 'FrameAgent',
      },
      pageUrl: 'https://main.example/page',
      userAgent: 'WebViewAgent',
      cookie: 'sid=main',
    );

    expect(merged, const {
      'referer': 'https://frame.example/page',
      'cookie': 'sid=frame',
      'user-agent': 'FrameAgent',
    });
  });

  test('missing headers are filled from the frame context', () {
    final merged = SniffHeaderAugmenter.mergeMissingHeaders(
      existing: const {},
      pageUrl: 'https://frame.example/page',
      userAgent: 'WebViewAgent',
      cookie: 'sid=frame',
    );

    expect(merged, const {
      'Referer': 'https://frame.example/page',
      'Cookie': 'sid=frame',
      'User-Agent': 'WebViewAgent',
    });
  });
}
