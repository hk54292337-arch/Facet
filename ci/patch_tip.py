import sys

p = 'Sources/App/RootView.swift'
s = open(p, encoding='utf-8').read()

old = '.safeAreaInset(edge: .top, spacing: 0) { VStack(spacing: 0) { UpdateBanner(); tipBar } }'
if old in s:
    new = ('.safeAreaInset(edge: .top, spacing: 0) { UpdateBanner() }\n'
           '        .onReceive(NotificationCenter.default.publisher(for: .facetShowTip)) { _ in\n'
           '            showTip = true\n'
           '        }')
    s = s.replace(old, new, 1)
    print('tip bar removed from top inset')

anchor = '    /// \u514d\u5361\u5bc6\u7248\u7531 start() \u76f4\u63a5\u653e\u884c\uff0c\u8fd9\u91cc\u4fdd\u7559\u7ed9\u4ed8\u8d39\u6784\u5efa\u7528\u3002\n    private var isFreeEdition: Bool {'
if anchor in s:
    s = s.replace(anchor, anchor.replace('private var isFreeEdition', 'var isFreeEdition'), 1)
    print('isFreeEdition -> internal')

if 'static let facetShowTip' not in s:
    s = s.rstrip() + '\n\nextension Notification.Name {\n    static let facetShowTip = Notification.Name("facetShowTip")\n}\n'
    print('notification added')

open(p, 'w', encoding='utf-8').write(s)
print('patched')
