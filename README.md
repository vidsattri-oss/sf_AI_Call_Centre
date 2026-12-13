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

---

## Security & Credential Storage Best Practices

In this repository, credentials are entered through the **Azure Setup** modal and stored in a Salesforce Hierarchy Custom Setting (`Azure_Call_Assistant_Config__c`), with all HTTP callouts executed server-side in Apex (`AzureIntegrationService.cls`) and API keys masked (`********`) before returning config metadata to LWC.

For **production deployments**, follow these Salesforce security best practices:

1. **Use Named Credentials & External Credentials (Recommended)**
   - Store API keys inside **Setup → Named Credentials → External Credentials** using Custom Headers (`Ocp-Apim-Subscription-Key` for Azure Speech, `api-key` or `Authorization` for Azure AI Foundry).
   - Salesforce encrypts the secrets at rest, Apex never reads raw keys directly, and you no longer need separate Remote Site Settings.
2. **Keep All API Keys Server-Side**
   - Never expose Azure Speech or Azure AI Foundry keys in LWC JavaScript, `localStorage`, or client-side `fetch()` calls. Always proxy external requests through Apex (`with sharing`).
3. **Restrict Setup Access via Permission Sets**
   - Grant access to configuration screens and credential objects only to System Administrators or designated Integration Admins, not standard call-center agents.
4. **Use Protected Custom Settings / Custom Metadata for Packaged Apps**
   - If distributing as a managed package, mark the Custom Setting or Custom Metadata Type as **Protected** so subscribers cannot inspect or query raw keys.
5. **Rotate Keys & Never Commit Secrets to Git**
   - Rotate Azure keys periodically in Azure Portal / Azure Key Vault, and never commit API keys, tokens, or `.sf`/`.sfdx` auth files to source control.

