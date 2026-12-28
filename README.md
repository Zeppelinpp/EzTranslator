<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/branding/eztranslator-logo-light.svg">
    <img src="docs/branding/eztranslator-logo.svg" alt="" width="120">
  </picture>
</p>

<h1 align="center">EzTranslator</h1>

<p align="center">Hold <kbd>Right Option</kbd> to translate text where you're reading.</p>

<p align="center">
  <img src="docs/branding/eztranslator-hero.svg" alt="A translation for the word stillness appears beside the pointer while Right Option is held." width="880">
</p>

## Install

**Requires macOS 15.2 or later.** EzTranslator runs as **FloatTranslator** in the menu bar and in System Settings.

1. Install the Xcode Command Line Tools once, if you don't already have them: `xcode-select --install`.
2. Build and open the app. Quit any running copy before updating.

   ```sh
   git clone https://github.com/Zeppelinpp/EzTranslator.git
   cd EzTranslator
   FLOAT_TRANSLATOR_SIGNING_IDENTITY=- ./build.sh
   open /Applications/FloatTranslator.app
   ```

3. Open **Settings** from the menu bar icon. In **Permissions**, enable **Accessibility** for the global shortcut and selected text, and **Screen Recording** for hover translation. Add FloatTranslator from Applications if it isn't listed. Reopen the app if macOS asks.
4. Start [Ollama](https://ollama.com/download/mac) and run `ollama pull qwen2.5:0.5b`, or choose **OpenAI-Compatible** in Settings and enter your API endpoint, key, and model.

[Latest source release](https://github.com/Zeppelinpp/EzTranslator/releases/latest) · [Keep permissions across updates](docs/installation.md)

## Translate

Hover over a word or select a passage. Hold **Right Option** to show its translation beside the pointer, and release to dismiss it.

Choose a **Target language** under **Settings → Translation**. The model detects the source language. Select **Automatic** to use the prompt’s language rules: by default, Chinese translates into English and other languages into Simplified Chinese.

Ollama's **Thinking** switch is off by default to keep translations fast. You can turn it on under **Settings → Translation** for models that support it.

## Develop

Run `./Scripts/test.sh` on macOS. See the [architecture guide](docs/architecture.md) for where to make changes.
