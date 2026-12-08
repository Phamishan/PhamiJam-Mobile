import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/services/thumbnail_url.dart';

void main() {
  test('asks Google image servers for a bigger cover', () {
    expect(
      hiResThumbnail('https://lh3.googleusercontent.com/abc=w60-h60-l90-rj'),
      'https://lh3.googleusercontent.com/abc=w1080-h1080-l90-rj',
    );
    expect(
      hiResThumbnail(
        'https://yt3.ggpht.com/xyz=s88-c-k-c0x00ffffff-no-rj',
        size: 544,
      ),
      'https://yt3.ggpht.com/xyz=s544-c-k-c0x00ffffff-no-rj',
    );
  });

  test('swaps small YouTube stills for the 480p one', () {
    expect(
      hiResThumbnail('https://i.ytimg.com/vi/abc123/mqdefault.jpg'),
      'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
    );
  });

  test('leaves other URLs alone', () {
    const big = 'https://i.ytimg.com/vi/abc123/maxresdefault.jpg';
    expect(hiResThumbnail(big), big);
    expect(hiResThumbnail(''), '');
    expect(
      hiResThumbnail('https://example.com/cover.png'),
      'https://example.com/cover.png',
    );
    expect(
      hiResThumbnail('https://lh3.googleusercontent.com/noparams'),
      'https://lh3.googleusercontent.com/noparams',
    );
  });
}
