/// 底栏五项固定导航（顺序即展示顺序）。
enum TeaTab {
  import('import', '入库'),
  library('library', '素材库'),
  assistant('assistant', '助手'),
  tagging('tagging', '打标'),
  treasure('treasure', '百宝箱');

  const TeaTab(this.id, this.label);

  final String id;
  final String label;
}
