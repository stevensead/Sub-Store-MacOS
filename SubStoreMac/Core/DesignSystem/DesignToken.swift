import SwiftUI

enum DesignToken {
  enum ColorToken {
    static let tint = SubStorePalette.control
    static let groupedBackground = SubStorePalette.desk
    static let secondaryGroupedBackground = SubStorePalette.card
    static let tertiaryGroupedBackground = SubStorePalette.subtle
    static let separator = SubStorePalette.line
    static let secondaryLabel = SubStorePalette.ink2
    static let tertiaryLabel = SubStorePalette.ink3
    static let blueSoft = SubStorePalette.primaryBg
  }

  enum Spacing {
    static let extraSmall: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let extraLarge: CGFloat = 20
    static let section: CGFloat = 24
  }

  enum Radius {
    static let badge: CGFloat = 4
    static let control: CGFloat = 10
    static let card: CGFloat = 12
    static let capsule: CGFloat = 999
  }

  enum Size {
    static let minimumHitTarget: CGFloat = 44
    static let resourceIcon: CGFloat = 40
    static let progressHeight: CGFloat = 4
  }
}
