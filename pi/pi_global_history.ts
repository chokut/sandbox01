//
// vim: tabstop=8 expandtab shiftwidth=4 softtabstop=4 
//

import { CustomEditor, type ExtensionAPI } from "@mariozechner/pi-coding-agent";
import { matchesKey } from "@mariozechner/pi-tui";
import { appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

const HISTORY_FILE = join(homedir(), ".pi", "agent", "global-input-history.jsonl");
const MAX_HISTORY = 1000;

interface HistoryEntry {
	text: string;
	timestamp: number;
}

class GlobalHistoryEditor extends CustomEditor {
	private getHistory: () => string[];
	private historyIndex = -1; // -1 は通常の入力（下書き）状態
	private draft = "";
	private isNavigatingHistory = false;

	constructor(
		tui: ConstructorParameters<typeof CustomEditor>[0],
		theme: ConstructorParameters<typeof CustomEditor>[1],
		keybindings: ConstructorParameters<typeof CustomEditor>[2],
		getHistory: () => string[],
	) {
		super(tui, theme, keybindings);
		this.getHistory = getHistory;

		// ユーザーが履歴テキストを直接編集し始めたら履歴ナビゲーション状態を解除
		const originalOnChange = this.onChange;
		this.onChange = (text: string) => {
			if (!this.isNavigatingHistory && this.historyIndex !== -1) {
				this.historyIndex = -1;
				this.draft = text;
			}
			originalOnChange?.(text);
		};
	}

	private applyHistoryText(text: string): void {
		this.isNavigatingHistory = true;
		try {
			this.setText(text);
		} finally {
			this.isNavigatingHistory = false;
		}
	}

	public resetHistoryState(): void {
		this.historyIndex = -1;
		this.draft = "";
	}

	override handleInput(data: string): void {
		const history = this.getHistory();
		const lines = this.getLines();
		const cursor = this.getCursor();

		// 上矢印キー：カーソルが1行目にあるときだけ過去の履歴へ遡る
		if (matchesKey(data, "up") && cursor.line === 0 && history.length > 0) {
			if (this.historyIndex === -1) {
				this.draft = this.getText();
				this.historyIndex = history.length - 1;
				this.applyHistoryText(history[this.historyIndex]);
				return;
			}
			if (this.historyIndex > 0) {
				this.historyIndex -= 1;
				this.applyHistoryText(history[this.historyIndex]);
				return;
			}
			return;
		}

		// 下矢印キー：履歴遡り中かつカーソルが最終行にあるときだけ新しい履歴へ進む
		if (matchesKey(data, "down") && this.historyIndex !== -1 && cursor.line === lines.length - 1) {
			if (this.historyIndex < history.length - 1) {
				this.historyIndex += 1;
				this.applyHistoryText(history[this.historyIndex]);
				return;
			}
			this.historyIndex = -1;
			this.applyHistoryText(this.draft);
			return;
		}

		super.handleInput(data);
	}
}

export default function globalHistoryExtension(pi: ExtensionAPI) {
	let history: string[] = [];
	let activeEditor: GlobalHistoryEditor | null = null;

	function loadHistory(): string[] {
		if (!existsSync(HISTORY_FILE)) return [];
		try {
			const lines = readFileSync(HISTORY_FILE, "utf-8").split("\n").filter(Boolean);
			const entries: string[] = [];
			for (const line of lines) {
				try {
					const parsed = JSON.parse(line) as HistoryEntry;
					if (parsed && typeof parsed.text === "string" && parsed.text.trim()) {
						if (entries[entries.length - 1] !== parsed.text) {
							entries.push(parsed.text);
						}
					}
				} catch {
					// 破損行はスキップ
				}
			}
			return entries.slice(-MAX_HISTORY);
		} catch {
			return [];
		}
	}

	function pushHistory(text: string) {
		if (!text.trim()) return;
		if (history[history.length - 1] === text) return;

		history.push(text);
		if (history.length > MAX_HISTORY) {
			history = history.slice(-MAX_HISTORY);
		}

		try {
			mkdirSync(dirname(HISTORY_FILE), { recursive: true });
			const entry: HistoryEntry = { text, timestamp: Date.now() };
			appendFileSync(HISTORY_FILE, JSON.stringify(entry) + "\n", "utf-8");

			const rawLines = readFileSync(HISTORY_FILE, "utf-8").split("\n").filter(Boolean);
			if (rawLines.length > MAX_HISTORY * 2) {
				const compacted = history
					.map((t) => JSON.stringify({ text: t, timestamp: Date.now() }))
					.join("\n");
				writeFileSync(HISTORY_FILE, compacted + "\n", "utf-8");
			}
		} catch {
			// 書き込み失敗時はメモリ上の履歴のみ維持
		}
	}

	pi.on("session_start", async (_event, ctx) => {
		history = loadHistory();

		if (ctx.hasUI) {
			ctx.ui.setEditorComponent((tui, theme, keybindings) => {
				activeEditor = new GlobalHistoryEditor(tui, theme, keybindings, () => history);
				return activeEditor;
			});
		}
	});

	pi.on("input", async (event) => {
		if (event.source === "interactive" && event.text.trim()) {
			pushHistory(event.text);
			activeEditor?.resetHistoryState();
		}
		return { action: "continue" };
	});
}

