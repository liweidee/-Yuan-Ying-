import 'package:yuanying/modules/hiker/models/hiker_rule_draft.dart';

class HikerRuleTemplate {
  const HikerRuleTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.draft,
  });

  final String id;
  final String name;
  final String description;
  final HikerRuleDraft draft;

  static List<HikerRuleTemplate> get builtIns => [
    HikerRuleTemplate(
      id: 'selector-template',
      name: '模板示例',
      description: '五段式选择器模板：覆盖首页、搜索、二级列表、分类、UA 和关键字',
      draft: HikerRuleDraft.blank().copyWithFields({
        'title': '示例影视',
        'type': 'video',
        'author': '示例作者',
        'version': 1,
        'group': '① 示例分组',
        'icon': '#1E88E5',
        'url':
            'hiker://empty##https://example.com/index.php/vod/show/'
            'id/fyclass/page/fypage.html',
        'col_type': 'movie_3',
        'class_name': '电影&电视剧&综艺&动漫',
        'class_url': '1&2&3&4',
        'area_name': '全部&大陆&香港&台湾',
        'area_url': '&大陆&香港&台湾',
        'year_name': '全部&2026&2025&2024',
        'year_url': '&2026&2025&2024',
        'sort_name': '最新&最热',
        'sort_url': 'time&hits',
        'find_rule':
            'body&&.module-items&&.module-item;'
            'a&&title;'
            'img&&data-src||data-original||src;'
            '.module-item-text&&Text;'
            'a&&href;'
            'movie_3',
        'search_url':
            'hiker://empty##https://example.com/index.php/vod/search/'
            'page/fypage/wd/**.html',
        'searchFind':
            'body&&.module-items&&.module-search-item;'
            '.module-card-item-title&&Text;'
            'a&&href;'
            '.module-item-note&&Text;'
            '.module-info-item-content&&Text;'
            'img&&data-src',
        'detail_col_type': 'movie_1',
        'detail_find_rule':
            'body&&.module-info&&.module-item-pic;'
            'h1&&Text;'
            'img&&data-src;'
            '.module-info-item-content&&Text;'
            'a&&href;'
            'movie_1',
        'sdetail_col_type': 'movie_1',
        'sdetail_find_rule':
            'body&&.module-info&&.module-item-pic;'
            'h1&&Text;'
            'img&&data-src;'
            '.module-info-item-content&&Text;'
            'a&&href;'
            'movie_1',
        'last_chapter_rule': '.module-item-note&&Text',
        'ua': 'mobile',
        'preRule': r'''
js:
var EXAMPLE_HEADERS = {
  'User-Agent': MOBILE_UA,
  'Referer': MY_HOME
};''',
        'proxy': 'https://old.example.com=>https://new.example.com',
      }),
    ),
    HikerRuleTemplate(
      id: 'code-block',
      name: '代码块示例',
      description: '完整 JS 模板：覆盖请求、列表、详情、选集、最新章节和预处理',
      draft: HikerRuleDraft.blank().copyWithFields({
        'title': '示例代码小程序',
        'type': 'video',
        'author': '示例作者',
        'version': 1,
        'group': '① 示例分组',
        'icon': '#43A047',
        'url': 'hiker://empty##https://example.com/list/fypage.html',
        'col_type': 'movie_3',
        'class_name': '电影&电视剧&综艺&动漫',
        'class_url': '1&2&3&4',
        'area_name': '全部&大陆&香港&台湾',
        'area_url': '&大陆&香港&台湾',
        'year_name': '全部&2026&2025&2024',
        'year_url': '&2026&2025&2024',
        'sort_name': '最新&最热',
        'sort_url': 'time&hits',
        'find_rule': r'''
js:
var html = request(MY_URL, {
  headers: {'User-Agent': MOBILE_UA, 'Referer': MY_HOME}
});
var nodes = pdfa(html, 'body&&.module-items&&.module-item');
var data = [];
for (var i = 0; i < nodes.length; i++) {
  var node = nodes[i];
  var title = pdfh(node, 'a&&title');
  if (!title) title = pdfh(node, '.module-card-item-title&&Text');
  var pic = pd(node, 'img&&data-src||data-original||src', MY_URL);
  var url = pd(node, 'a&&href', MY_URL);
  if (!title || !url) continue;
  data.push({
    title: title,
    pic_url: pic,
    desc: pdfh(node, '.module-item-text&&Text'),
    url: url,
    col_type: 'movie_3',
    extra: {id: 'item_' + i}
  });
}
setResult({data: data});''',
        'search_url':
            'hiker://empty##https://example.com/index.php/vod/search/'
            'page/fypage/wd/**.html',
        'searchFind': r'''
js:
var html = request(MY_URL, {
  headers: {'User-Agent': MOBILE_UA, 'Referer': MY_HOME}
});
var nodes = pdfa(html, 'body&&.module-items&&.module-search-item');
var data = [];
for (var i = 0; i < nodes.length; i++) {
  var node = nodes[i];
  var title = pdfh(node, '.module-card-item-title&&Text');
  var url = pd(node, 'a&&href', MY_URL);
  if (!title || !url) continue;
  data.push({
    title: title,
    url: url,
    desc: pdfh(node, '.module-item-note&&Text'),
    content: pdfh(node, '.module-info-item-content&&Text'),
    pic_url: pd(node, 'img&&data-src', MY_URL),
    col_type: 'text_1'
  });
}
setResult({data: data});''',
        'detail_col_type': 'movie_1',
        'detail_find_rule': r'''
js:
var html = request(MY_URL, {
  headers: {'User-Agent': MOBILE_UA, 'Referer': MY_HOME}
});
var data = [];
data.push({
  title: pdfh(html, 'h1&&Text'),
  pic_url: pd(html, 'img&&data-src', MY_URL),
  desc: pdfh(html, '.module-info-item-content&&Text'),
  url: pd(html, '.module-item-pic&&a&&href', MY_URL),
  col_type: 'movie_1'
});
data.push({col_type: 'line_blank'});
var nodes = pdfa(html, 'body&&.module-play-list&&a');
for (var i = 0; i < nodes.length; i++) {
  var title = pdfh(nodes[i], 'Text');
  var url = pd(nodes[i], 'href', MY_URL);
  if (!title || !url) continue;
  data.push({title: title, url: url, col_type: 'text_5'});
}
setResult({data: data});''',
        'sdetail_col_type': 'movie_1',
        'sdetail_find_rule': r'''
js:
var html = request(MY_URL, {
  headers: {'User-Agent': MOBILE_UA, 'Referer': MY_HOME}
});
var data = [];
data.push({
  title: pdfh(html, 'h1&&Text'),
  pic_url: pd(html, 'img&&data-src', MY_URL),
  desc: pdfh(html, '.module-info-item-content&&Text'),
  url: pd(html, '.module-item-pic&&a&&href', MY_URL),
  col_type: 'movie_1'
});
setResult({data: data});''',
        'last_chapter_rule': r'''
js:
var html = request(MY_URL, {
  headers: {'User-Agent': MOBILE_UA, 'Referer': MY_HOME}
});
setResult(pdfh(html, '.module-item-note&&Text'));''',
        'ua': 'mobile',
        'preRule': r'''
js:
var EXAMPLE_HEADERS = {
  'User-Agent': MOBILE_UA,
  'Referer': MY_HOME
};''',
        'proxy': 'https://old.example.com=>https://new.example.com',
      }),
    ),
  ];
}
