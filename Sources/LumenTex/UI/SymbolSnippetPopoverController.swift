import LumenTexCore
import AppKit

public final class SymbolSnippetPopoverController: NSViewController {
    public var onInsertSnippet: ((String, Int) -> Void)?

    private struct SymbolEntry {
        let glyph: String
        let latex: String
        let cursorBack: Int
    }

    private struct SnippetEntry {
        let title: String
        let subtitle: String
        let body: String
        let cursorBack: Int
    }

    private let greekSymbols: [SymbolEntry] = [
        .init(glyph: "α", latex: "\\alpha", cursorBack: 0),
        .init(glyph: "β", latex: "\\beta", cursorBack: 0),
        .init(glyph: "γ", latex: "\\gamma", cursorBack: 0),
        .init(glyph: "δ", latex: "\\delta", cursorBack: 0),
        .init(glyph: "ε", latex: "\\epsilon", cursorBack: 0),
        .init(glyph: "ζ", latex: "\\zeta", cursorBack: 0),
        .init(glyph: "η", latex: "\\eta", cursorBack: 0),
        .init(glyph: "θ", latex: "\\theta", cursorBack: 0),
        .init(glyph: "λ", latex: "\\lambda", cursorBack: 0),
        .init(glyph: "μ", latex: "\\mu", cursorBack: 0),
        .init(glyph: "ν", latex: "\\nu", cursorBack: 0),
        .init(glyph: "ξ", latex: "\\xi", cursorBack: 0),
        .init(glyph: "π", latex: "\\pi", cursorBack: 0),
        .init(glyph: "ρ", latex: "\\rho", cursorBack: 0),
        .init(glyph: "σ", latex: "\\sigma", cursorBack: 0),
        .init(glyph: "τ", latex: "\\tau", cursorBack: 0),
        .init(glyph: "φ", latex: "\\phi", cursorBack: 0),
        .init(glyph: "ψ", latex: "\\psi", cursorBack: 0),
        .init(glyph: "ω", latex: "\\omega", cursorBack: 0),
        .init(glyph: "Γ", latex: "\\Gamma", cursorBack: 0),
        .init(glyph: "Δ", latex: "\\Delta", cursorBack: 0),
        .init(glyph: "Θ", latex: "\\Theta", cursorBack: 0),
        .init(glyph: "Λ", latex: "\\Lambda", cursorBack: 0),
        .init(glyph: "Σ", latex: "\\Sigma", cursorBack: 0),
        .init(glyph: "Φ", latex: "\\Phi", cursorBack: 0),
        .init(glyph: "Ψ", latex: "\\Psi", cursorBack: 0),
        .init(glyph: "Ω", latex: "\\Omega", cursorBack: 0)
    ]

    private let mathSymbols: [SymbolEntry] = [
        .init(glyph: "∑", latex: "\\sum_{i=1}^{n}", cursorBack: 0),
        .init(glyph: "∏", latex: "\\prod_{i=1}^{n}", cursorBack: 0),
        .init(glyph: "∫", latex: "\\int_{a}^{b}", cursorBack: 0),
        .init(glyph: "∂", latex: "\\partial", cursorBack: 0),
        .init(glyph: "∇", latex: "\\nabla", cursorBack: 0),
        .init(glyph: "∞", latex: "\\infty", cursorBack: 0),
        .init(glyph: "±", latex: "\\pm", cursorBack: 0),
        .init(glyph: "×", latex: "\\times", cursorBack: 0),
        .init(glyph: "·", latex: "\\cdot", cursorBack: 0),
        .init(glyph: "≤", latex: "\\leq", cursorBack: 0),
        .init(glyph: "≥", latex: "\\geq", cursorBack: 0),
        .init(glyph: "≠", latex: "\\neq", cursorBack: 0),
        .init(glyph: "≈", latex: "\\approx", cursorBack: 0),
        .init(glyph: "≡", latex: "\\equiv", cursorBack: 0),
        .init(glyph: "∈", latex: "\\in", cursorBack: 0),
        .init(glyph: "∉", latex: "\\notin", cursorBack: 0),
        .init(glyph: "⊂", latex: "\\subset", cursorBack: 0),
        .init(glyph: "∪", latex: "\\cup", cursorBack: 0),
        .init(glyph: "∩", latex: "\\cap", cursorBack: 0),
        .init(glyph: "∀", latex: "\\forall", cursorBack: 0),
        .init(glyph: "∃", latex: "\\exists", cursorBack: 0),
        .init(glyph: "→", latex: "\\rightarrow", cursorBack: 0),
        .init(glyph: "⇒", latex: "\\Rightarrow", cursorBack: 0),
        .init(glyph: "⇔", latex: "\\Leftrightarrow", cursorBack: 0),
        .init(glyph: "a/b", latex: "\\frac{}{}", cursorBack: 3),
        .init(glyph: "√x", latex: "\\sqrt{}", cursorBack: 1),
        .init(glyph: "x̂", latex: "\\hat{}", cursorBack: 1),
        .init(glyph: "x̄", latex: "\\bar{}", cursorBack: 1),
        .init(glyph: "x⃗", latex: "\\vec{}", cursorBack: 1),
        .init(glyph: "ℝ", latex: "\\mathbb{R}", cursorBack: 0)
    ]

    private let snippets: [SnippetEntry] = [
        .init(
            title: L("Figure"),
            subtitle: "Centered figure with caption & label",
            body: """
            \\begin{figure}[htbp]
              \\centering
              \\includegraphics[width=0.85\\linewidth]{figures/image.png}
              \\caption{Caption text.}
              \\label{fig:example}
            \\end{figure}
            """,
            cursorBack: 0
        ),
        .init(
            title: L("Table (booktabs)"),
            subtitle: "Publication-grade 3-column table",
            body: """
            \\begin{table}[htbp]
              \\centering
              \\caption{Results summary.}
              \\label{tab:results}
              \\begin{tabular}{lcc}
                \\toprule
                Method & Metric A & Metric B \\\\
                \\midrule
                Baseline & 0.82 & 0.79 \\\\
                Ours     & \\textbf{0.94} & \\textbf{0.91} \\\\
                \\bottomrule
              \\end{tabular}
            \\end{table}
            """,
            cursorBack: 0
        ),
        .init(
            title: L("Equation"),
            subtitle: "Numbered equation environment",
            body: """
            \\begin{equation}
              \\label{eq:example}
              y = f(x) + \\epsilon
            \\end{equation}
            """,
            cursorBack: 0
        ),
        .init(
            title: L("Align (Multi-line Math)"),
            subtitle: "Aligned multi-line derivation",
            body: """
            \\begin{align}
              a &= b + c \\\\
                &= d + e
            \\end{align}
            """,
            cursorBack: 0
        ),
        .init(
            title: L("Two-Column Subfigures"),
            subtitle: "Side-by-side figures (subcaption)",
            body: """
            \\begin{figure}[htbp]
              \\centering
              \\begin{subfigure}{0.48\\linewidth}
                \\centering
                \\includegraphics[width=\\linewidth]{figures/fig_a.png}
                \\caption{First subfigure.}
                \\label{fig:a}
              \\end{subfigure}
              \\hfill
              \\begin{subfigure}{0.48\\linewidth}
                \\centering
                \\includegraphics[width=\\linewidth]{figures/fig_b.png}
                \\caption{Second subfigure.}
                \\label{fig:b}
              \\end{subfigure}
              \\caption{Combined comparison.}
              \\label{fig:ab}
            \\end{figure}
            """,
            cursorBack: 0
        ),
        .init(
            title: L("Itemize (Bullet List)"),
            subtitle: "Unordered list",
            body: """
            \\begin{itemize}
              \\item First item
              \\item Second item
            \\end{itemize}
            """,
            cursorBack: 0
        ),
        .init(
            title: L("Matrix (bmatrix)"),
            subtitle: "2×2 bracketed matrix",
            body: """
            \\begin{bmatrix}
              a & b \\\\
              c & d
            \\end{bmatrix}
            """,
            cursorBack: 0
        ),
        .init(
            title: L("Theorem & Proof"),
            subtitle: "amsthm theorem + proof block",
            body: """
            \\begin{theorem}
              \\label{thm:main}
              Statement of the theorem.
            \\end{theorem}
            \\begin{proof}
              Proof goes here.
            \\end{proof}
            """,
            cursorBack: 0
        )
    ]

    private let tabControl = NSSegmentedControl(labels: [L("Greek"), L("Math"), L("Snippets")], trackingMode: .selectOne, target: nil, action: nil)
    private let scrollView = NSScrollView()
    private let contentHost = NSView()

    public override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 340))
        setupUI()
    }

    private func setupUI() {
        tabControl.selectedSegment = 0
        tabControl.segmentStyle = .rounded
        tabControl.controlSize = .small
        tabControl.target = self
        tabControl.action = #selector(tabChanged)
        tabControl.translatesAutoresizingMaskIntoConstraints = false

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(tabControl)
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            tabControl.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            tabControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            scrollView.topAnchor.constraint(equalTo: tabControl.bottomAnchor, constant: 8),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8)
        ])

        rebuildContent()
    }

    @objc private func tabChanged() {
        rebuildContent()
    }

    private func rebuildContent() {
        let docView = FlippedContainerView()
        docView.translatesAutoresizingMaskIntoConstraints = false

        let vstack = NSStackView()
        vstack.orientation = .vertical
        vstack.alignment = .leading
        vstack.spacing = 6
        vstack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(vstack)

        NSLayoutConstraint.activate([
            vstack.topAnchor.constraint(equalTo: docView.topAnchor, constant: 4),
            vstack.bottomAnchor.constraint(equalTo: docView.bottomAnchor, constant: -4),
            vstack.leadingAnchor.constraint(equalTo: docView.leadingAnchor, constant: 2),
            vstack.trailingAnchor.constraint(equalTo: docView.trailingAnchor, constant: -2)
        ])

        switch tabControl.selectedSegment {
        case 0:
            addSymbolGrid(greekSymbols, to: vstack)
        case 1:
            addSymbolGrid(mathSymbols, to: vstack)
        default:
            addSnippetList(to: vstack)
        }

        scrollView.documentView = docView
        docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor).isActive = true
    }

    private func addSymbolGrid(_ list: [SymbolEntry], to container: NSStackView) {
        let cols = 6
        var idx = 0
        while idx < list.count {
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 5
            row.distribution = .fillEqually
            for c in 0..<cols {
                if idx + c < list.count {
                    let entry = list[idx + c]
                    let btn = NSButton(title: entry.glyph, target: self, action: #selector(handleSymbolClick(_:)))
                    btn.bezelStyle = .rounded
                    btn.font = NSFont.systemFont(ofSize: 15)
                    btn.toolTip = entry.latex
                    btn.tag = (tabControl.selectedSegment * 1000) + (idx + c)
                    btn.heightAnchor.constraint(equalToConstant: 32).isActive = true
                    row.addArrangedSubview(btn)
                } else {
                    row.addArrangedSubview(NSView())
                }
            }
            container.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: container.widthAnchor).isActive = true
            idx += cols
        }
    }

    private func addSnippetList(to container: NSStackView) {
        for (i, snip) in snippets.enumerated() {
            let btn = NSButton(title: "\(snip.title)  —  \(snip.subtitle)", target: self, action: #selector(handleSnippetClick(_:)))
            btn.bezelStyle = .rounded
            btn.alignment = .left
            btn.font = NSFont.systemFont(ofSize: 12)
            btn.tag = i
            btn.toolTip = snip.body
            btn.heightAnchor.constraint(equalToConstant: 28).isActive = true
            container.addArrangedSubview(btn)
            btn.widthAnchor.constraint(equalTo: container.widthAnchor).isActive = true
        }
    }

    @objc private func handleSymbolClick(_ sender: NSButton) {
        let group = sender.tag / 1000
        let idx = sender.tag % 1000
        let list = (group == 0) ? greekSymbols : mathSymbols
        guard list.indices.contains(idx) else { return }
        let entry = list[idx]
        onInsertSnippet?(entry.latex, entry.cursorBack)
    }

    @objc private func handleSnippetClick(_ sender: NSButton) {
        guard snippets.indices.contains(sender.tag) else { return }
        let snip = snippets[sender.tag]
        onInsertSnippet?(snip.body + "\n", snip.cursorBack)
    }
}

private final class FlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}
