import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/agent_ui/services/agent_bootstrap_script.dart';

void main() {
  test('injects endpoint, token and model without deleting history', () {
    final script = AgentBootstrapScript.build(
      baseUrl: 'http://127.0.0.1:9978',
      token: 'secret',
      model: 'model-x',
    );
    expect(script, contains('http://127.0.0.1:9978'));
    expect(script, contains('secret'));
    expect(script, contains('model-x'));
    expect(script, contains('access-control'));
    expect(script, contains('chat-next-web-store'));
    expect(script, isNot(contains('deleteDatabase')));
  });

  test('preserves html and injects after head', () {
    const html = '<html><head><title>x</title></head><body>ok</body></html>';
    final result = AgentBootstrapScript.inject(
      html,
      baseUrl: 'http://127.0.0.1:1',
      token: 't',
      model: 'm',
    );
    expect(result, contains('<title>x</title>'));
    expect(result.indexOf('<script>'), greaterThan(result.indexOf('<head>')));
  });
}
