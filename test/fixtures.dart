const card = '''
<div class="horizontal-card">
  <a href="/watch?v=42"><img class="main-thumb" src="/poster.jpg"></a>
  <div class="thumb-container"><div class="duration">12:34</div>
    <div class="stats-container"><div class="stat-item">96%</div><div class="stat-item">523</div></div></div>
  <div class="title">示例影片</div><div class="subtitle">作者 • 2 天前</div>
</div>''';

const simpleCard = '''
<a href="/watch?v=99"><div class="home-rows-videos-div"><img src="/cover.jpg">
  <div class="home-rows-videos-title">下一集</div></div></a>''';

String homeHtml({bool signedIn = false}) =>
    '''
  ${signedIn ? '<a id="user-modal-trigger" href="/user/7"></a><div id="user-modal-dp-wrapper"><span id="user-modal-name">测试账户</span></div>' : ''}
  <div><img alt="本期推荐" src="/banner.jpg"></div>
  <div id="home-banner-wrapper"><h4>本周精选</h4><!-- /watch?v=42 --></div>
  <div id="home-rows-wrapper"><div>$card</div><div>$card</div><div>$card</div></div>''';

String videoHtml({String source = ''}) =>
    '''
  <h1 id="shareBtn-title">示例影片</h1>
  <video id="player" poster="/poster.jpg">$source</video>
  <div class="video-details-wrapper"><div><h3>示例详情</h3><div class="video-caption-text">剧情简介</div></div></div>
  <span id="video-artist-name">作者</span><div class="single-video-tag"><a>#示例 (20)</a></div>
  <div id="related-tabcontent">$simpleCard</div>''';

/// Watch page fragments a signed-in visitor sees: form token, like state,
/// list checkboxes and the subscribe form.
const memberHtml = '''
  <input type="hidden" name="_token" value="tok123">
  <input type="hidden" name="like-user-id" value="7">
  <input type="hidden" name="like-status" value="1">
  <div class="playlist-checkbox-wrapper"><span>稍後觀看</span><input type="checkbox" id="WL" checked></div>
  <div class="playlist-checkbox-wrapper"><span>我的清单</span><input type="checkbox" id="PL9"></div>
  <form id="video-subscribe-form">
    <input name="subscribe-user-id" value="7">
    <input name="subscribe-artist-id" value="300">
    <input name="subscribe-status" value="">
  </form>''';

/// Series list on the watch page; the first entry is the video itself.
const seriesHtml = '''
  <div id="playlist-top-block"><h4><a href="/playlist?list=s1">示例系列</a></h4></div>
  <div id="playlist-scroll">
    <div class="playlist-hover-wrap"><a href="/watch?v=42"><img src="/a.jpg"></a><div class="title">示例影片</div></div>
    <div class="playlist-hover-wrap"><a href="/watch?v=43"><img src="/b.jpg"></a><div class="title">第二集</div></div>
  </div>''';
