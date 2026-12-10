import 'package:flutter_test/flutter_test.dart';
import 'package:planora/core/utils/deep_link_utils.dart';

void main() {
  group('DeepLinkUtils invite parsing & URL generation', () {
    test('extractInviteToken handles path, legacy hash, custom scheme, and relative URLs', () {
      expect(
        DeepLinkUtils.extractInviteToken(
          Uri.parse('https://planora-456d0.web.app/invite/tok-web-123'),
        ),
        'tok-web-123',
      );
      expect(
        DeepLinkUtils.extractInviteToken(
          Uri.parse('https://planora-456d0.web.app/#/invite/tok-hash-456'),
        ),
        'tok-hash-456',
      );
      expect(
        DeepLinkUtils.extractInviteToken(
          Uri.parse('planora://invite/tok-scheme-789'),
        ),
        'tok-scheme-789',
      );
      expect(
        DeepLinkUtils.extractInviteToken(Uri.parse('/invite/tok-rel-000')),
        'tok-rel-000',
      );
      expect(DeepLinkUtils.extractInviteToken(Uri.parse('/plan')), isNull);
      expect(DeepLinkUtils.extractInviteToken(Uri.parse('/invite/')), isNull);
    });

    test('buildShareableInviteUrl emits clean path URLs without hash fragments', () {
      expect(
        DeepLinkUtils.buildShareableInviteUrl(
          '/invite/abc123',
          isWeb: false,
        ),
        'https://planora-456d0.web.app/invite/abc123',
      );
      expect(
        DeepLinkUtils.buildShareableInviteUrl(
          'invite/abc123',
          isWeb: true,
          currentWebUri: Uri.parse('http://localhost:8787/expense'),
        ),
        'http://localhost:8787/invite/abc123',
      );
      expect(
        DeepLinkUtils.buildShareableInviteUrl(
          '/invite/abc123',
          isWeb: true,
          currentWebUri: Uri.parse('https://planora-456d0.web.app/plan'),
        ),
        'https://planora-456d0.web.app/invite/abc123',
      );
    });
  });
}
