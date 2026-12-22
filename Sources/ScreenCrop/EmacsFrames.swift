import AppKit

/// Emacs can keep a frame maximized internally even when Accessibility accepts a resize.
final class EmacsFrames {
    private let session = UUID().uuidString
    private var clients: [pid_t: URL] = [:]
    private var retryAfter: [pid_t: Date] = [:]

    /// Emacs may give the entire width change to the rightmost column.
    /// Carry the current proportion through the resize, including on restoration.
    private func preservingColumnSplit(_ resize: String) -> String {
        """
        (let* ((window-resize-pixelwise t)
               (root (frame-root-window f))
               (left (window-left-child root))
               (right (and left (window-next-sibling left)))
               (ratio (and right (not (window-next-sibling right))
                           (/ (float (window-pixel-width left)) (window-pixel-width root)))))
          \(resize)
          (sit-for 0.08)
          (when (and ratio (window-valid-p left) (eq root (frame-root-window f))
                     (eq left (window-left-child root)) (eq right (window-next-sibling left)))
            (let ((delta (- (round (* ratio (window-pixel-width root))) (window-pixel-width left))))
              (unless (zerop delta)
                (ignore-errors (window-resize left delta t nil t))))))
        """
    }

    func fit(pid: pid_t, client: URL, frames: [CGRect], screen: CGRect, working: CGRect, target: CGRect) {
        guard retryAfter[pid, default: .distantPast] <= Date() else { return }
        let placements = frames.compactMap { frame -> String? in
            guard let dest = WindowGather.fittedFrame(frame, screen: screen, working: working, target: target)
            else { return nil }
            let points = [frame.minX, frame.minY, frame.maxX, frame.maxY, dest.minX, dest.minY, dest.width, dest.height]
            return "(" + points.map { String(Int($0.rounded())) }.joined(separator: " ") + ")"
        }
        guard !placements.isEmpty else { return }
        let resize = preservingColumnSplit("""
            (when maximized
              (set-frame-parameter f 'fullscreen nil)
              (sit-for 0.08))
            (let* ((width (nth 6 p))
                   (text-width (max 1 (+ (frame-text-width f) (- width (frame-pixel-width f))))))
              (set-frame-size f text-width (max 1 (+ (frame-text-height f) (- (nth 7 p) (frame-pixel-height f)))) t)
              (sit-for 0.08)
              ;; The Mac port can update the outer bounds while retaining the old redisplay width.
              (when (and (eq (window-system f) 'mac) (/= (frame-pixel-width f) width))
                (set-frame-width f (max 1 (- text-width 16)) nil t)
                (sit-for 0.15)
                (set-frame-width f text-width nil t)))
            """)
        let expression = """
        (let ((changed nil) (frame-resize-pixelwise t))
          (dolist (f (visible-frame-list))
            (when (and (memq (window-system f) '(mac ns))
                       (not (frame-parent f))
                       (memq (frame-parameter f 'fullscreen) '(nil maximized)))
              (let* ((edges (frame-edges f 'outer-edges))
                     (p (seq-find (lambda (row) (equal edges (seq-take row 4))) '(\(placements.joined(separator: " "))))))
                (when p
                  (let ((maximized (eq (frame-parameter f 'fullscreen) 'maximized)))
                    \(resize)
                    (set-frame-position f (nth 4 p) (nth 5 p))
                    (set-frame-parameter f 'screencrop-session
                      (when maximized (list "\(session)" (frame-pixel-width f) (frame-pixel-height f))))
                    (setq changed t))))))
          changed)
        """
        clients[pid] = client
        if !evaluate(expression, pid: pid, client: client) {
            // A stopped server or a frame that cannot fit should not spawn a client every scan.
            retryAfter[pid] = Date().addingTimeInterval(30)
        }
    }

    func restore() {
        let expression = """
        (progn
          (dolist (f (frame-list))
            (let ((mark (frame-parameter f 'screencrop-session)))
              (when (equal (car-safe mark) "\(session)")
                (set-frame-parameter f 'screencrop-session nil)
                (when (and (null (frame-parameter f 'fullscreen))
                           (equal (cdr mark) (list (frame-pixel-width f) (frame-pixel-height f))))
                  \(preservingColumnSplit("(set-frame-parameter f 'fullscreen 'maximized)"))))))
          t)
        """
        for (pid, client) in clients { _ = evaluate(expression, pid: pid, client: client) }
        clients.removeAll()
        retryAfter.removeAll()
    }

    private func evaluate(_ expression: String, pid: pid_t, client: URL) -> Bool {
        let process = Process()
        let output = Pipe()
        process.executableURL = client
        process.arguments = ["--alternate-editor=/usr/bin/false", "--timeout=2", "--eval",
                             "(when (= (emacs-pid) \(pid)) (require 'seq) \(expression))"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return process.terminationStatus == 0 && String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "t"
    }

    static func visibleFrames(pid: pid_t) -> [CGRect] {
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard row[kCGWindowOwnerPID as String] as? pid_t == pid, row[kCGWindowLayer as String] as? Int == 0,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
    }
}
