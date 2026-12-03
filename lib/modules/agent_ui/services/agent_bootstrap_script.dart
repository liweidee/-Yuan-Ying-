// lib/modules/agent_ui/services/agent_bootstrap_script.dart

import 'dart:convert';

/// 生成 NextChat 启动配置脚本。
///
/// 脚本在 HTML 解析早期执行，只修正接口配置和模型字段；聊天历史、
/// 自定义 Mask 等业务数据保持不变。
abstract final class AgentBootstrapScript {
  static String inject(
    String html, {
    required String baseUrl,
    required String token,
    required String model,
  }) {
    final script = build(baseUrl: baseUrl, token: token, model: model);
    final head = html.indexOf('<head>');
    if (head < 0) return '$script\n$html';
    return html.replaceRange(head + 6, head + 6, '\n$script\n');
  }

  static String build({
    required String baseUrl,
    required String token,
    required String model,
  }) {
    final urlJson = jsonEncode(baseUrl);
    final tokenJson = jsonEncode(token);
    final modelJson = jsonEncode(model);
    return '''
<script>
(function(){
  try {
    var url=$urlJson;
    var token=$tokenJson;
    var model=$modelJson;
    var changed=false;
    var idbChanged=false;

    function parse(raw){
      try { return raw ? JSON.parse(raw) : null; } catch(e) { return null; }
    }
    function applyModel(store){
      if(!store || !store.state) return false;
      var state=store.state;
      state.modelConfig=state.modelConfig||{};
      var next=state.modelConfig;
      var dirty=false;
      if(next.model!==model){next.model=model;dirty=true;}
      if(next.providerName!=='OpenAI'){next.providerName='OpenAI';dirty=true;}
      if(next.stream!==true){next.stream=true;dirty=true;}
      return dirty;
    }
    function applySessions(store){
      if(!store || !store.state || !Array.isArray(store.state.sessions)) return false;
      var dirty=false;
      store.state.sessions.forEach(function(session){
        if(!session)return;
        session.mask=session.mask||{};
        session.mask.modelConfig=session.mask.modelConfig||{};
        var cfg=session.mask.modelConfig;
        if(cfg.model!==model){cfg.model=model;dirty=true;}
        if(cfg.providerName!=='OpenAI'){cfg.providerName='OpenAI';dirty=true;}
        if(cfg.stream!==true){cfg.stream=true;dirty=true;}
      });
      return dirty;
    }
    function applyMasks(store){
      if(!store || !store.state || !store.state.masks ||
         typeof store.state.masks!=='object') return false;
      var dirty=false;
      Object.keys(store.state.masks).forEach(function(key){
        var mask=store.state.masks[key];
        if(!mask)return;
        mask.modelConfig=mask.modelConfig||{};
        var cfg=mask.modelConfig;
        if(cfg.model!==model){cfg.model=model;dirty=true;}
        if(cfg.providerName!=='OpenAI'){cfg.providerName='OpenAI';dirty=true;}
        if(cfg.stream!==true){cfg.stream=true;dirty=true;}
      });
      return dirty;
    }

    var accessKey='access-control';
    var access=parse(localStorage.getItem(accessKey))||{state:{},version:2};
    access.state=access.state||{};
    if(access.state.useCustomConfig!==true){access.state.useCustomConfig=true;changed=true;}
    if(access.state.provider!=='OpenAI'){access.state.provider='OpenAI';changed=true;}
    if(access.state.openaiUrl!==url){access.state.openaiUrl=url;changed=true;}
    if(access.state.openaiApiKey!==token){access.state.openaiApiKey=token;changed=true;}
    if(access.state.needCode!==false){access.state.needCode=false;changed=true;}
    localStorage.setItem(accessKey,JSON.stringify(access));

    var appKey='app-config';
    var app=parse(localStorage.getItem(appKey))||{state:{},version:4};
    if(applyModel(app))changed=true;
    localStorage.setItem(appKey,JSON.stringify(app));

    var sessionKey='chat-next-web-store';
    var sessions=parse(localStorage.getItem(sessionKey));
    if(sessions&&applySessions(sessions)){
      localStorage.setItem(sessionKey,JSON.stringify(sessions));
    }

    var maskKey='mask-store';
    var masks=parse(localStorage.getItem(maskKey));
    if(masks&&applyMasks(masks)){
      localStorage.setItem(maskKey,JSON.stringify(masks));
    }

    try {
      var request=indexedDB.open('keyval-store');
      request.onerror=function(){};
      request.onblocked=function(){};
      request.onsuccess=function(event){
        var db=event.target.result;
        try {
          var stores=Array.from(db.objectStoreNames);
          if(!stores.length){db.close();return;}
          var pending=stores.length;
          stores.forEach(function(name){
            try {
              var tx=db.transaction(name,'readwrite');
              var store=tx.objectStore(name);
              var keys=['access-control','app-config'];
              keys.forEach(function(key){
                try{
                  var get=store.get(key);
                  get.onsuccess=function(){
                    if(get.result!==undefined)idbChanged=true;
                  };
                  store.delete(key);
                }catch(e){}
              });
              var done=function(){
                if(--pending<=0){
                  db.close();
                  if(idbChanged){location.reload();}
                }
              };
              tx.oncomplete=done;
              tx.onerror=done;
              tx.onabort=done;
            }catch(e){
              if(--pending<=0)db.close();
            }
          });
        }catch(e){db.close();}
      };
    }catch(e){}
  } catch(e) {}
})();
</script>''';
  }
}
