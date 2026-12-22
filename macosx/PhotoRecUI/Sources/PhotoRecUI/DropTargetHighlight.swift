import SwiftUI

struct DropTargetHighlight: View {
    var body: some View {
        RoundedRectangle(cornerRadius: PhotoRecDesign.cornerRadius)
            .strokeBorder(Color.accentColor, lineWidth: PhotoRecDesign.dropStrokeWidth)
            .padding(PhotoRecDesign.dropPadding)
            .allowsHitTesting(false)
    }
}

#Preview {
    DropTargetHighlight()
        .frame(width: 320, height: 200)
}
