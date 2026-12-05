import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/agent_llm/services/agent_tool_registry.dart';
import 'package:yuanying/modules/agent_llm/services/capability_bootstrap.dart';

void main() {
  tearDown(AgentToolRegistry.instance.clear);

  test('registers AI, sandbox and service tools together', () {
    CapabilityBootstrap.initAll();
    final names = AgentToolRegistry.instance.toolNames.toSet();
    expect(
      names,
      containsAll(<String>[
        'search_video',
        'open_app_page',
        'run_script',
        'site_config_list',
        'site_config_add',
        'site_config_update',
        'site_config_delete',
        'site_config_select',
        'manual_source_list',
        'manual_source_read',
        'manual_source_create_local',
        'manual_source_write_local',
        'dr3_run',
        'dr2_run',
        'cat_run',
        'manual_source_add',
        'manual_source_update',
        'manual_source_set_enabled',
        'manual_source_delete',
        'live_config_list',
        'live_config_add',
        'live_config_update',
        'live_config_delete',
        'live_config_select',
        'danmaku_config_list',
        'danmaku_config_add',
        'danmaku_config_update',
        'danmaku_config_delete',
        'danmaku_config_select',
        'danmaku_auto_match_set',
        'sandbox_status',
        'sandbox_exec',
        'sandbox_install',
        'sandbox_job',
        'sandbox_runtime_status',
        'sandbox_runtime_install',
        'sandbox_service_list',
        'sandbox_service_create',
        'sandbox_service_logs',
        'sandbox_service_control',
      ]),
    );
    expect(names.length, 48);
  });
}
