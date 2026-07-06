let helpBubbleCounter = 0;

/**
 * Renders a compact, clickable help icon that reveals a contextual help bubble.
 *
 * @param content The HTML content to display inside the help bubble.
 * @param bubbleId An optional unique ID for the help bubble. If not provided, a unique ID will be generated.
 * @returns An HTML string for the help bubble component.
 */
export function renderHelpBubble(content: string, bubbleId?: string): string {
  const id = bubbleId ?? `help-bubble-${helpBubbleCounter++}`;
  return `
    <span class="help-bubble-container">
      <button
        type="button"
        class="help-trigger"
        aria-controls="${id}"
        aria-expanded="false"
        aria-label="Show help"
      >?</button>
      <span class="help-bubble" id="${id}" role="dialog" aria-modal="false" hidden>
        ${content}
      </span>
    </span>
  `;
}
