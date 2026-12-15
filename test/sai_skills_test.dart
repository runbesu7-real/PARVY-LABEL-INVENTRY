import 'package:flutter_test/flutter_test.dart';
import 'package:rda_app/services/ai_agent_service.dart';
import 'package:rda_app/services/sai_skills.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('SaiSkills unit tests', () {
    test('searchCatalog finds products by family and volume', () {
      final res = SaiSkills.searchCatalog(query: 'FM 250');
      final matches = res['matches'] as List<dynamic>;
      expect(matches, isNotEmpty);
      expect(
        matches.any((m) => (m['productName'] as String).toLowerCase().contains('fm')),
        isTrue,
      );
    });

    test('calculateRda computes exact adjustment and net payable', () {
      final res = SaiSkills.calculateRda(
        rateDifference: 12.5,
        quantity: 40,
        invoiceValue: 5000,
      );
      expect(res['adjustmentAmount'], 500.0);
      expect(res['netPayable'], 4500.0);
    });

    test('getRecentDeductions returns structured ledger map', () {
      final res = SaiSkills.getRecentDeductions(limit: 5);
      expect(res.containsKey('count'), isTrue);
      expect(res.containsKey('entries'), isTrue);
      expect(res.containsKey('pendingSyncCount'), isTrue);
    });

    test('buildDomainContext includes live inventory snapshot and playbook', () {
      final ctx = SaiSkills.buildDomainContext();
      expect(ctx, contains('[EXPERT SKILLS & DOMAIN PLAYBOOK]'));
      expect(ctx, contains('[LIVE INVENTORY SNAPSHOT'));
      expect(ctx, contains('[RECENT DEDUCTION LEDGER]'));
    });

    test('AiAgentService.executeTool dispatches new skills', () {
      final agent = AiAgentService();
      final rda = agent.executeTool('calculate_rda', {
        'rate_difference': 10,
        'quantity': 5,
      });
      expect(rda['adjustmentAmount'], 50.0);

      final search = agent.executeTool('search_catalog', {'query': 'TZ'});
      expect(search['count'], greaterThan(0));
    });

    test('prepareBatchDeductions handles grouped volumes and flags unmatched/overstock rows', () {
      final agent = AiAgentService();
      final res = agent.prepareBatchDeductions([
        {'batch_id': 'LL-2601', 'product_name': '1000ml', 'quantity': 87},
        {'batch_id': 'LL-2601', 'product_name': '250ml', 'quantity': 45},
        {'batch_id': 'TZ-2603', 'product_name': '250ml', 'quantity': 90},
        {'batch_id': 'TZ-2603', 'product_name': '500ml', 'quantity': 25},
        {'batch_id': 'TZ-2603', 'product_name': '100ml', 'quantity': 300},
      ]);
      final items = res['items'] as List<dynamic>;
      expect(items.length, 5);
      expect(items[0]['productName'], 'LL - 1000mL');
      expect(items[0]['readyToLog'], isTrue);
      expect(items[1]['productName'], 'LL - 250mL');
      expect(items[1]['readyToLog'], isTrue);
      expect(items[2]['productName'], 'TZ - 250 mL');
      expect(items[2]['readyToLog'], isTrue);
      expect(items[3]['readyToLog'], isFalse);
      expect(items[4]['productName'], 'TZ - 100 mL');
      expect(items[4]['readyToLog'], isTrue);
    });

    test('SaiSkills.openAiTools normalizes all tool declarations for Groq/OpenAI', () {
      final groqTools = SaiSkills.openAiTools;
      expect(groqTools.length, SaiSkills.toolDeclarations.length);
      for (final tool in groqTools) {
        expect(tool['type'], 'function');
        final fn = tool['function'] as Map<String, dynamic>;
        expect(fn['name'], isNotEmpty);
        final params = fn['parameters'] as Map<String, dynamic>;
        expect(params['type'], 'object');
      }
      final batchTool = groqTools.firstWhere(
        (t) => (t['function'] as Map<String, dynamic>)['name'] == 'prepare_batch_deductions',
      );
      final batchParams = (batchTool['function'] as Map<String, dynamic>)['parameters'] as Map<String, dynamic>;
      final itemsSchema = (batchParams['properties'] as Map<String, dynamic>)['items'] as Map<String, dynamic>;
      expect(itemsSchema['type'], 'array');
      final itemProps = (itemsSchema['items'] as Map<String, dynamic>)['properties'] as Map<String, dynamic>;
      expect((itemProps['quantity'] as Map<String, dynamic>)['type'], 'integer');
    });

    test('AiAgentService supports switching between Gemini and Groq providers with automatic models', () async {
      SharedPreferences.setMockInitialValues({});
      final agent = AiAgentService();
      await agent.init();

      await agent.saveProviderSettings(
        provider: AiAgentService.providerGroq,
        geminiApiKey: 'AIza_test_123',
        groqApiKey: 'gsk_test_123',
      );
      expect(agent.isGroqActive, isTrue);
      expect(agent.activeProviderLabel, 'Groq');
      expect(agent.activeModel, 'openai/gpt-oss-120b');
      expect(agent.hasGeminiKey, isTrue);
      expect(agent.hasGroqKey, isTrue);
      expect(agent.hasApiKey, isTrue);

      await agent.saveProvider(AiAgentService.providerGemini);
      expect(agent.isGroqActive, isFalse);
      expect(agent.activeProviderLabel, 'Gemini');
      expect(agent.activeModel, 'gemini-4-argon');
      expect(agent.hasApiKey, isTrue);
    });
  });
}
