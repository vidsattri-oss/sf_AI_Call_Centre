# Salesforce AI Call Center Workspace

A three-section Salesforce Lightning Web Component (LWC) application for recording live calls, transcribing Caller/Agent conversations via **Azure Speech Service**, summarizing & assessing calls with **Azure AI Foundry (`gpt-6-luna`)**, and creating pre-populated Salesforce **Cases**.

![AI Call Center Workspace Demo](assets/demo.gif)

Target Org: `https://orgfarm-7a7f7fca1e-dev-ed.develop.lightning.force.com`

---

## Screen Layout (3 Sections)

1. **Left Section — Case Details**
   - Searchable **Account Name** lookup
   - Searchable **Caller Name** (Contact lookup or free-text caller name)
   - **Subject** (auto-populated by `gpt-6-luna` on End Call)
   - **Case Summary** (auto-populated by `gpt-6-luna` on End Call)
   - **Transcript** (synced from live call window)
   - **Create Case** button (creates `Case` and attaches the recorded `.wav` audio file)

2. **Center Section — Live Call Recording & Transcript**
   - **Start Call** / **End Call & Analyze** controls with live call timer
   - **Active Speaker Toggle** (`Caller` / `Agent`)
   - Live browser audio recording (16kHz Mono PCM WAV) + HTML5 audio playback
   - Real-time **Caller & Agent** transcript window via Azure Speech Service
   - **Sample Call** button & manual line entry for quick testing without a microphone

3. **Right Section (Extreme Right) — Call Assessment**
   - **Customer Sentiment** (Positive / Neutral / Negative, score %, rationale)
   - **Agent Sentiment** (Positive / Neutral / Negative, score %, rationale)
   - **Overall Score** (out of 5.0)
   - **5-Parameter Call Rating**:
     1. Greeting & Opening
     2. Active Listening & Empathy
     3. Problem Understanding & Accuracy
     4. Resolution & Next Steps
     5. Communication Clarity & Tone

---

## Quick Setup & Deploy

### 1. Install Salesforce CLI (if not already installed)
```bash
npm install -g @salesforce/cli
```
*(Or download the installer from https://developer.salesforce.com/tools/salesforcecli)*

### 2. Authorize Your Org
```bash
sf org login web --instance-url https://orgfarm-7a7f7fca1e-dev-ed.develop.lightning.force.com --alias orgfarm-dev --set-default
```

### 3. Deploy Metadata & Assign Permission Set
```bash
sf project deploy start --source-dir force-app --target-org orgfarm-dev
sf org assign permset --name Call_Center_AI_Assistant_Access --target-org orgfarm-dev
```

### 4. Open the App & Configure Azure Setup Window
```bash
sf org open --target-org orgfarm-dev --path /lightning/n/Call_Center_AI_Workspace
```
1. In the **AI Call Center** app, click **Azure Setup** in the top-right header.
2. Enter your values:
   - **Speech Region** (e.g., `eastus`) & **Speech API Key**
   - **Foundry Chat Completions Endpoint** (e.g., `https://<your-resource>.services.ai.azure.com/models/chat/completions?api-version=2024-05-01-preview`)
   - **Model / Deployment Name**: `gpt-6-luna`
   - **Foundry API Key**
3. Click **Test Connections** and **Save Configuration**.
4. *(If your Azure Speech region is not `eastus` or your Foundry endpoint uses a custom subdomain, add those base URLs in Salesforce **Setup → Remote Site Settings**.)*
