import 'package:client/services/ai/agent.dart';
import 'package:client/widgets/mention_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AI session title keeps mention labels and drops internal tokens', () {
    expect(
      aiSessionTitleFromMessage('@test-mysql\uE000分析下这个数据库'),
      'test-mysql分析下这个数据库',
    );
    expect(
      aiSessionTitleFromMessage('帮我分析 @test-mysql\uE000 的数据库'),
      '帮我分析 test-mysql 的数据库',
    );
    expect(
      aiSessionTitleFromMessage('@test-mysql\uE000'),
      'test-mysql',
    );
  });

  test('MentionSegmentSerializer.plainText renders labels without markers', () {
    expect(
      MentionSegmentSerializer.plainText('帮我分析 @test-mysql\uE000 的数据库'),
      '帮我分析 test-mysql 的数据库',
    );
    expect(MentionSegmentSerializer.plainText('普通 @ 文本'), '普通 @ 文本');
  });

  test('AI session title keeps normal @ text and truncates long titles', () {
    expect(aiSessionTitleFromMessage('联系 support@example.com 处理'), '联系 support@example.com 处理');
    final longMessage = '@test-mysql\uE000 ${'a' * 50}';
    final title = aiSessionTitleFromMessage(longMessage);
    expect(title.length, 40);
    expect(title.endsWith('…'), isTrue);
  });
}
