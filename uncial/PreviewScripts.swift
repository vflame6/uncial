/// The app-authored JavaScript the preview runs. Page scripts stay disabled; these are injected
/// through `WKUserScript` / `evaluateJavaScript`: they read layout to keep scrolling in sync, count
/// matches for the find bar, put a copy button on code blocks, and say which link the pointer is over.
nonisolated enum PreviewScripts {
    static let messageHandlerName = "uncialScroll"

    /// Reports the 1-based source line at the top of the viewport whenever the page scrolls.
    /// Throttled with `setTimeout`, not `requestAnimationFrame`: animation frames stop for a
    /// window that is not frontmost, timers do not.
    static let observer = #"""
    (function () {
      if (window.__uncialObserver) { return; }
      window.__uncialObserver = true;
      var ticking = false;
      function report() {
        ticking = false;
        var best = null;
        var bestTop = -Infinity;
        var elements = document.querySelectorAll('[data-sourcepos]');
        for (var i = 0; i < elements.length; i++) {
          var m = /^(\d+):\d+-(\d+):\d+$/.exec(elements[i].getAttribute('data-sourcepos'));
          if (!m) { continue; }
          var r = elements[i].getBoundingClientRect();
          if (r.height <= 0) { continue; }
          if (r.top <= 1 && r.top > bestTop) {
            best = { s: +m[1], t: +m[2], top: r.top, h: r.height };
            bestTop = r.top;
          }
        }
        var line = 1;
        if (best) {
          var span = best.t - best.s + 1;
          var frac = Math.min(Math.max(-best.top / best.h, 0), 1);
          line = best.s + frac * span;
        }
        window.webkit.messageHandlers.uncialScroll.postMessage({ line: line, y: window.scrollY });
      }
      window.addEventListener('scroll', function () {
        if (!ticking) { ticking = true; setTimeout(report, 40); }
      }, { passive: true });
    })();
    """#

    /// Scrolls so the block containing the fractional 1-based `line` sits at the top edge.
    static func scrollToLine(_ line: Double) -> String {
        #"""
        (function (line) {
          var best = null;
          var elements = document.querySelectorAll('[data-sourcepos]');
          for (var i = 0; i < elements.length; i++) {
            var m = /^(\d+):\d+-(\d+):\d+$/.exec(elements[i].getAttribute('data-sourcepos'));
            if (!m) { continue; }
            var s = +m[1];
            if (s <= line && (!best || s >= best.s)) { best = { e: elements[i], s: s, t: +m[2] }; }
          }
          if (!best) { window.scrollTo(0, 0); return; }
          var r = best.e.getBoundingClientRect();
          var span = best.t - best.s + 1;
          var frac = Math.min(Math.max((line - best.s) / span, 0), 1);
          window.scrollTo(0, r.top + window.scrollY + frac * r.height);
        })(\#(line));
        """#
    }

    /// The message handler a copy button posts its code block's text to.
    static let copyHandlerName = "uncialCopy"

    /// Puts a copy button (Lucide 1.47.0's copy icon, a check for a moment after a click) at the top
    /// right of every code block: each `pre` that holds a `code`, but not the front matter's and nothing
    /// inside a diagram. A click posts the code as the page shows it, without the fence's own last line
    /// break, to the `uncialCopy` handler; the app writes the pasteboard. The body is replaced on every
    /// render, so `refreshCopyButtons` runs this again.
    ///
    /// The block is wrapped in `div.code-block`, which takes over its bottom margin (so `:last-child`
    /// rules still reach it) and is not positioned: the line-number gutter's labels sit inside the `pre`
    /// and are placed against the article, which a positioned box around them would replace. The button
    /// hangs from a zero-height anchor ahead of the `pre` instead. Only buttons made here listen, so a
    /// document's own `button.copy-code` does nothing, and the button has no text: the find bar's count
    /// and the page's `innerText` stay the document's.
    static let copyButtons = #"""
    (function () {
      if (window.__uncialCopyButtons) { return; }
      var ICON = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">';
      var COPY = ICON + '<rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/></svg>';
      var DONE = ICON + '<path d="M20 6 9 17l-5-5"/></svg>';
      var decorated = new WeakSet();
      function codeText(pre) {
        var text = (pre.querySelector('code') || pre).innerText;
        return text.charAt(text.length - 1) === '\n' ? text.slice(0, -1) : text;
      }
      function makeButton(pre) {
        var button = document.createElement('button');
        button.type = 'button';
        button.className = 'copy-code';
        button.title = 'Copy';
        button.setAttribute('aria-label', 'Copy');
        button.innerHTML = COPY;
        var timer = null;
        button.addEventListener('click', function (event) {
          event.preventDefault();
          window.webkit.messageHandlers.uncialCopy.postMessage(codeText(pre));
          button.classList.add('copied');
          button.innerHTML = DONE;
          clearTimeout(timer);
          timer = setTimeout(function () {
            button.classList.remove('copied');
            button.innerHTML = COPY;
          }, 1500);
        });
        return button;
      }
      function decorate() {
        var blocks = document.querySelectorAll('pre');
        for (var i = 0; i < blocks.length; i++) {
          var pre = blocks[i];
          if (decorated.has(pre) || !pre.parentNode || !pre.querySelector('code')) { continue; }
          if (pre.closest('.front-matter, figure.mermaid')) { continue; }
          decorated.add(pre);
          var block = document.createElement('div');
          block.className = 'code-block';
          var anchor = document.createElement('div');
          anchor.className = 'copy-code-anchor';
          anchor.appendChild(makeButton(pre));
          pre.parentNode.insertBefore(block, pre);
          block.appendChild(anchor);
          block.appendChild(pre);
        }
      }
      window.__uncialCopyButtons = decorate;
      decorate();
    })();
    """#

    /// Gives the code blocks of a body that was just swapped in their copy buttons.
    static let refreshCopyButtons = "if (window.__uncialCopyButtons) { window.__uncialCopyButtons(); }"

    /// The message handler the page posts the link under the pointer to.
    static let hoverHandlerName = "uncialHover"

    /// Posts the destination of the link the pointer is over to the `uncialHover` handler, as the page
    /// resolved it (`a.href`: absolute, the host in its ASCII form), and an empty text when the pointer
    /// leaves the link or the page; each change once. The window shows it, so a link's text cannot hide
    /// where a click would go. It listens on the document, which a body swap leaves in place; the link
    /// under the pointer goes with the old body without an event, so `forgetHover` runs after a swap.
    static let linkHover = #"""
    (function () {
      if (window.__uncialHover) { return; }
      window.__uncialHover = function () { report(''); };
      var last = '';
      function report(href) {
        href = href || '';
        if (href === last) { return; }
        last = href;
        window.webkit.messageHandlers.uncialHover.postMessage(href);
      }
      function link(node) {
        return node && node.closest ? node.closest('a[href]') : null;
      }
      document.addEventListener('mouseover', function (event) {
        var found = link(event.target);
        report(found ? found.href : '');
      }, true);
      document.addEventListener('mouseout', function (event) {
        if (!event.relatedTarget) { report(''); }
      }, true);
    })();
    """#

    /// Says that the pointer is over no link, until it moves over one again.
    static let forgetHover = "if (window.__uncialHover) { window.__uncialHover(); }"

    /// Number of occurrences of `query` in the page's visible text (the find bar's count), folded the way
    /// `WKWebView.find` matches: case, diacritics and ß ignored, so the count and the matches it selects
    /// agree (BUG-29: "resume" counted 1 of the 4 it selected, "strasse" found no "Straße").
    static func countMatches(_ query: String) -> String {
        """
        (function() {
          function fold(s) { return s.normalize("NFD").replace(/\\p{M}/gu, "").toLowerCase().replace(/ß/g, "ss"); }
          var q = fold(\(JavaScriptLiteral.string(query)));
          if (!q) { return 0; }
          var t = fold(document.body.innerText);
          var n = 0, i = 0;
          while ((i = t.indexOf(q, i)) !== -1) { n += 1; i += q.length; }
          return n;
        })()
        """
    }

    /// The page's current text selection (Use Selection for Find).
    static let selectedText = "window.getSelection().toString()"
}
