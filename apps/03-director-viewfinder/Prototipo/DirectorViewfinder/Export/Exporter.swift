import UIKit

/// Exportación de la shot list: CSV (RFC 4180, UTF-8) y PDF tipo storyboard (A4 apaisado).
enum Exporter {

    // MARK: - CSV

    static let csvHeader = [
        "id", "fecha", "proyecto", "escena", "plano", "toma", "camara", "modo",
        "sensor_ancho_mm", "sensor_alto_mm", "optica", "focal_mm", "squeeze", "aspect_entrega",
        "fov_h_grados", "fov_v_grados", "focal_equiv_ff_mm", "zoom_movil", "fuera_de_rango",
        "latitud", "longitud", "altitud_m", "notas", "imagen"
    ]

    static func csvField(_ value: String) -> String {
        if value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    static func csv(for shots: [Shot]) -> String {
        let iso = ISO8601DateFormatter()
        func num(_ v: Double?, _ digits: Int = 2) -> String {
            guard let v else { return "" }
            return String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), v)
        }
        var lines = [csvHeader.joined(separator: ",")]
        for s in shots {
            let row: [String] = [
                s.id.uuidString, iso.string(from: s.createdAt), s.project, s.scene, s.shotLabel, s.take,
                s.cameraName, s.modeName, num(s.sensorWidthMM), num(s.sensorHeightMM), s.lensName,
                num(s.focalLengthMM, 1), num(s.squeeze), s.deliveryAspectName,
                num(s.horizontalFOV), num(s.verticalFOV), num(s.equivalentFocalFF, 1), num(s.phoneZoomFactor),
                s.outOfRange ? "si" : "no", num(s.latitude, 6), num(s.longitude, 6), num(s.altitude, 1),
                s.notes, "\(s.id.uuidString)/\(s.framedFile ?? s.originalFile)"
            ]
            lines.append(row.map(csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    static func exportDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Export", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func fileStamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmm"
        return f.string(from: Date())
    }

    static func writeCSV(shots: [Shot]) throws -> URL {
        let url = try exportDirectory().appendingPathComponent("ShotList-\(fileStamp()).csv")
        // BOM para que Excel detecte UTF-8 (acentos en notas).
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(csv(for: shots).utf8))
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - PDF

    /// Storyboard: 6 viñetas por página (3 x 2) con claqueta, cámara, óptica y notas.
    static func writePDF(shots: [Shot], title: String, imageURL: (Shot) -> URL) throws -> URL {
        let url = try exportDirectory().appendingPathComponent("Storyboard-\(fileStamp()).pdf")
        let page = CGRect(x: 0, y: 0, width: 842, height: 595)   // A4 apaisado en puntos
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: title,
            kCGPDFContextCreator as String: "Director Viewfinder (prototipo)"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format)

        let margin: CGFloat = 28, gap: CGFloat = 12, header: CGFloat = 36
        let cols = 3, rows = 2, perPage = cols * rows
        let cellW = (page.width - 2 * margin - CGFloat(cols - 1) * gap) / CGFloat(cols)
        let cellH = (page.height - 2 * margin - header - CGFloat(rows - 1) * gap) / CGFloat(rows)
        let imageH = min(cellW / 1.78, cellH - 70)

        let titleAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 16), .foregroundColor: UIColor.black]
        let slateAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 9), .foregroundColor: UIColor.black]
        let bodyAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 7.5), .foregroundColor: UIColor.darkGray]
        let dateF = DateFormatter()
        dateF.dateStyle = .short
        dateF.timeStyle = .short
        dateF.locale = Locale(identifier: "es_ES")
        let pageCount = max(1, Int(ceil(Double(shots.count) / Double(perPage))))

        try renderer.writePDF(to: url) { ctx in
            for p in 0..<pageCount {
                ctx.beginPage()
                (title as NSString).draw(at: CGPoint(x: margin, y: margin), withAttributes: titleAttrs)
                ("Página \(p + 1)/\(pageCount)" as NSString).draw(
                    at: CGPoint(x: page.width - margin - 70, y: page.height - margin + 8), withAttributes: bodyAttrs)

                let slice = shots.dropFirst(p * perPage).prefix(perPage)
                for (i, shot) in slice.enumerated() {
                    let col = i % cols, row = i / cols
                    let origin = CGPoint(x: margin + CGFloat(col) * (cellW + gap),
                                         y: margin + header + CGFloat(row) * (cellH + gap))
                    let imgBox = CGRect(x: origin.x, y: origin.y, width: cellW, height: imageH)
                    UIColor(white: 0.92, alpha: 1).setFill()
                    UIBezierPath(rect: imgBox).fill()
                    // Miniatura: evita incrustar fotos de 12 MP en el PDF.
                    if let img = UIImage(contentsOfFile: imageURL(shot).path),
                       let thumb = img.preparingThumbnail(of: CGSize(width: 900, height: 900 / max(img.size.width / img.size.height, 0.1))) {
                        let r = aspectFit(thumb.size, in: imgBox)
                        thumb.draw(in: r)
                    }
                    UIColor.lightGray.setStroke()
                    UIBezierPath(rect: imgBox).stroke()

                    var y = imgBox.maxY + 4
                    (shot.slateText as NSString).draw(in: CGRect(x: origin.x, y: y, width: cellW, height: 12), withAttributes: slateAttrs)
                    y += 13
                    let lines = [
                        "\(shot.cameraName) · \(shot.modeName)",
                        "\(shot.lensName) · \(String(format: "%.0f", shot.focalLengthMM)) mm"
                            + (shot.squeeze > 1 ? " · \(String(format: "%g", shot.squeeze))x" : "")
                            + " · \(shot.deliveryAspectName)",
                        String(format: "FOV H %.1f° · V %.1f° · eq. FF %.0f mm", shot.horizontalFOV, shot.verticalFOV, shot.equivalentFocalFF)
                            + (shot.outOfRange ? " · FUERA DE RANGO" : ""),
                        dateF.string(from: shot.createdAt)
                            + (shot.latitude.map { lat in String(format: " · %.5f, %.5f", lat, shot.longitude ?? 0) } ?? ""),
                        shot.notes
                    ]
                    let body = lines.filter { !$0.isEmpty }.joined(separator: "\n")
                    (body as NSString).draw(in: CGRect(x: origin.x, y: y, width: cellW, height: origin.y + cellH - y),
                                            withAttributes: bodyAttrs)
                }
            }
        }
        return url
    }

    static func aspectFit(_ size: CGSize, in box: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return box }
        let s = min(box.width / size.width, box.height / size.height)
        let w = size.width * s, h = size.height * s
        return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
    }
}
