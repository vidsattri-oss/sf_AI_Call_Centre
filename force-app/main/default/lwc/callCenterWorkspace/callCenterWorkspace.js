import { LightningElement, track } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getConfig from '@salesforce/apex/AzureIntegrationService.getConfig';
import transcribeAudio from '@salesforce/apex/AzureIntegrationService.transcribeAudio';
import classifyLiveSpeaker from '@salesforce/apex/AzureIntegrationService.classifyLiveSpeaker';
import analyzeCallTranscript from '@salesforce/apex/AzureIntegrationService.analyzeCallTranscript';
import searchAccounts from '@salesforce/apex/CallWorkspaceController.searchAccounts';
import searchContacts from '@salesforce/apex/CallWorkspaceController.searchContacts';
import createCaseFromCall from '@salesforce/apex/CallWorkspaceController.createCaseFromCall';
import { encodeWavFromFloat32 } from './wavEncoder';

const DEFAULT_PARAMETERS = [
    { name: 'Greeting & Opening', score: 0, scoreDisplay: '— / 5', percent: 0, feedback: '' },
    { name: 'Active Listening & Empathy', score: 0, scoreDisplay: '— / 5', percent: 0, feedback: '' },
    { name: 'Problem Understanding & Accuracy', score: 0, scoreDisplay: '— / 5', percent: 0, feedback: '' },
    { name: 'Resolution & Next Steps', score: 0, scoreDisplay: '— / 5', percent: 0, feedback: '' },
    { name: 'Communication Clarity & Tone', score: 0, scoreDisplay: '— / 5', percent: 0, feedback: '' }
];

export default class CallCenterWorkspace extends NavigationMixin(LightningElement) {
    // Config state
    showSetupModal = false;
    isSpeechConfigured = false;
    isFoundryConfigured = false;

    // Left Section: Case Details
    accountSearchTerm = '';
    selectedAccountId = null;
    selectedAccountName = '';
    @track accountOptions = [];
    showAccountDropdown = false;

    callerName = '';
    selectedContactId = null;
    selectedContactName = '';
    @track contactOptions = [];
    showContactDropdown = false;

    caseSubject = '';
    caseSummary = '';
    plainTranscript = '';
    isCreatingCase = false;
    createdCaseId = null;
    createdCaseNumber = '';

    // Center Section: Recording & Transcript
    isRecording = false;
    isAnalyzing = false;
    durationSeconds = 0;
    timerInterval = null;
    segmentInterval = null;
    @track transcriptEntries = [];
    entryCounter = 0;

    // Audio Recording internals
    mediaStream = null;
    audioContext = null;
    processorNode = null;
    sourceNode = null;
    segmentAudioChunks = [];
    inputSampleRate = 48000;

    // Right Section: Call Assessment
    hasAssessment = false;
    overallScore = '—';
    customerSentimentLabel = 'Pending';
    customerSentimentScore = null;
    customerSentimentReason = '';
    agentSentimentLabel = 'Pending';
    agentSentimentScore = null;
    agentSentimentReason = '';
    @track assessmentParameters = JSON.parse(JSON.stringify(DEFAULT_PARAMETERS));

    connectedCallback() {
        this.refreshConfigStatus();
    }

    disconnectedCallback() {
        this.cleanupAudioResources();
    }

    async refreshConfigStatus() {
        try {
            const cfg = await getConfig();
            this.isSpeechConfigured = cfg.isSpeechConfigured;
            this.isFoundryConfigured = cfg.isFoundryConfigured;
        } catch (err) {
            this.showToast('Config Error', this.extractError(err), 'error');
        }
    }

    // Header getters
    get speechStatusLabel() {
        return this.isSpeechConfigured ? 'Azure Speech: Ready' : 'Azure Speech: Setup Needed';
    }
    get speechStatusClass() {
        return this.isSpeechConfigured ? 'status-pill status-ok' : 'status-pill status-warn';
    }
    get foundryStatusLabel() {
        return this.isFoundryConfigured ? 'Foundry gpt-6-luna: Ready' : 'Foundry: Setup Needed';
    }
    get foundryStatusClass() {
        return this.isFoundryConfigured ? 'status-pill status-ok' : 'status-pill status-warn';
    }

    // Setup Modal handlers
    handleOpenSetup() {
        this.showSetupModal = true;
    }
    handleCloseSetup() {
        this.showSetupModal = false;
    }
    handleConfigSaved(event) {
        const cfg = event.detail;
        this.isSpeechConfigured = cfg.isSpeechConfigured;
        this.isFoundryConfigured = cfg.isFoundryConfigured;
        this.showSetupModal = false;
        this.showToast('Saved', 'Azure configuration updated.', 'success');
    }

    // Left Section: Account & Contact Lookups
    async handleAccountSearchChange(event) {
        this.accountSearchTerm = event.target.value;
        try {
            this.accountOptions = await searchAccounts({ searchTerm: this.accountSearchTerm });
            this.showAccountDropdown = this.accountOptions.length > 0;
        } catch (err) {
            this.showToast('Search Error', this.extractError(err), 'error');
        }
    }

    async handleAccountFocus() {
        if (this.accountOptions.length === 0) {
            this.accountOptions = await searchAccounts({ searchTerm: this.accountSearchTerm || '' });
        }
        this.showAccountDropdown = this.accountOptions.length > 0;
    }

    async handleSelectAccount(event) {
        this.selectedAccountId = event.currentTarget.dataset.id;
        this.selectedAccountName = event.currentTarget.dataset.name;
        this.accountSearchTerm = this.selectedAccountName;
        this.showAccountDropdown = false;
        this.selectedContactId = null;
        this.selectedContactName = '';
        this.callerName = '';
        try {
            this.contactOptions = await searchContacts({
                searchTerm: '',
                accountId: this.selectedAccountId
            });
        } catch (err) {
            this.contactOptions = [];
        }
    }

    async handleClearAccount() {
        this.selectedAccountId = null;
        this.selectedAccountName = '';
        this.accountSearchTerm = '';
        this.contactOptions = [];
    }

    async handleCallerSearchChange(event) {
        this.callerName = event.target.value;
        try {
            this.contactOptions = await searchContacts({
                searchTerm: this.callerName,
                accountId: this.selectedAccountId
            });
            this.showContactDropdown = this.contactOptions.length > 0;
        } catch (err) {
            this.showToast('Search Error', this.extractError(err), 'error');
        }
    }

    async handleCallerFocus() {
        if (this.contactOptions.length === 0) {
            this.contactOptions = await searchContacts({
                searchTerm: this.callerName || '',
                accountId: this.selectedAccountId
            });
        }
        this.showContactDropdown = this.contactOptions.length > 0;
    }

    handleSelectContact(event) {
        const ds = event.currentTarget.dataset;
        this.selectedContactId = ds.id;
        this.selectedContactName = ds.name;
        this.callerName = ds.name;
        if (ds.accountId && !this.selectedAccountId) {
            this.selectedAccountId = ds.accountId;
            this.selectedAccountName = ds.accountName;
            this.accountSearchTerm = ds.accountName;
        }
        this.showContactDropdown = false;
    }

    handleClearContact() {
        this.selectedContactId = null;
        this.selectedContactName = '';
    }

    handleSubjectChange(event) {
        this.caseSubject = event.target.value;
    }
    handleSummaryChange(event) {
        this.caseSummary = event.target.value;
    }
    handlePlainTranscriptChange(event) {
        this.plainTranscript = event.target.value;
    }

    get createdCaseUrl() {
        return this.createdCaseId ? `/lightning/r/Case/${this.createdCaseId}/view` : '#';
    }
    handleNavigateToCase(event) {
        event.preventDefault();
        if (!this.createdCaseId) {
            return;
        }
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: this.createdCaseId,
                objectApiName: 'Case',
                actionName: 'view'
            }
        });
    }
    get createCaseButtonLabel() {
        return this.isCreatingCase ? 'Creating Case...' : 'Create Case';
    }

    // Center Section: Recording & Transcript
    get formattedDuration() {
        const mins = String(Math.floor(this.durationSeconds / 60)).padStart(2, '0');
        const secs = String(this.durationSeconds % 60).padStart(2, '0');
        return `${mins}:${secs}`;
    }
    get recordButtonLabel() {
        return this.isRecording ? 'Recording...' : 'Start Call';
    }
    get recordButtonIcon() {
        return this.isRecording ? 'utility:record' : 'utility:unmuted';
    }
    get isEndCallDisabled() {
        return this.isAnalyzing || (!this.isRecording && !this.hasTranscriptEntries && !this.plainTranscript);
    }
    get hasTranscriptEntries() {
        return this.transcriptEntries.length > 0;
    }

    async handleToggleRecording() {
        if (this.isRecording) {
            return;
        }
        try {
            await this.startAudioCapture();
        } catch (err) {
            this.showToast('Microphone Error', this.extractError(err), 'error');
        }
    }

    async startAudioCapture() {
        if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
            throw new Error('Browser microphone access is unavailable. Ensure HTTPS or localhost.');
        }

        this.mediaStream = await navigator.mediaDevices.getUserMedia({ audio: true });
        const AudioCtx = window.AudioContext || window.webkitAudioContext;
        this.audioContext = new AudioCtx();
        this.inputSampleRate = this.audioContext.sampleRate;

        this.sourceNode = this.audioContext.createMediaStreamSource(this.mediaStream);
        this.processorNode = this.audioContext.createScriptProcessor(4096, 1, 1);

        this.segmentAudioChunks = [];
        this.durationSeconds = 0;
        this.isRecording = true;

        this.processorNode.onaudioprocess = (event) => {
            if (!this.isRecording) {
                return;
            }
            const channelData = new Float32Array(event.inputBuffer.getChannelData(0));
            this.segmentAudioChunks.push(channelData);
        };

        this.sourceNode.connect(this.processorNode);
        this.processorNode.connect(this.audioContext.destination);

        this.timerInterval = setInterval(() => {
            this.durationSeconds += 1;
        }, 1000);

        // Stream 2.5-second segments to Azure Speech Service for fast live transcription
        this.segmentInterval = setInterval(() => {
            this.flushSegmentToAzureSpeech('Live');
        }, 2500);
    }

    async flushSegmentToAzureSpeech(speakerLabel) {
        if (this.segmentAudioChunks.length === 0) {
            return;
        }
        const merged = this.mergeFloat32Chunks(this.segmentAudioChunks);
        this.segmentAudioChunks = [];

        if (merged.length < this.inputSampleRate * 0.25) {
            return;
        }

        // Skip silent segments to avoid unnecessary Azure Speech calls
        let sumSquares = 0;
        for (let i = 0; i < merged.length; i += 1) {
            sumSquares += merged[i] * merged[i];
        }
        const rms = Math.sqrt(sumSquares / merged.length);
        if (rms < 0.002) {
            return;
        }

        if (!this.isSpeechConfigured) {
            return;
        }

        try {
            const { base64 } = encodeWavFromFloat32(merged, this.inputSampleRate);
            const res = await transcribeAudio({
                base64Audio: base64,
                contentType: 'audio/wav; codecs=audio/pcm; samplerate=16000'
            });
            if (res && res.recognizedText) {
                const recentHistory = this.transcriptEntries
                    .slice(-4)
                    .map((e) => `${e.speaker}: ${e.text}`)
                    .join('\n');
                let detectedSpeaker = 'Caller';
                try {
                    detectedSpeaker = await classifyLiveSpeaker({
                        recentHistory,
                        latestText: res.recognizedText
                    });
                } catch (e) {
                    detectedSpeaker = this.transcriptEntries.length % 2 === 0 ? 'Agent' : 'Caller';
                }
                this.appendTranscriptEntry(detectedSpeaker, res.recognizedText);
            }
        } catch (err) {
            this.showToast('Azure Speech Warning', this.extractError(err), 'warning');
        }
    }

    async handleEndCall() {
        if (this.isRecording) {
            this.isRecording = false;
            await this.flushSegmentToAzureSpeech('Live');
            this.cleanupAudioResources();
        }

        const transcriptText = this.plainTranscript || this.buildPlainTranscript();
        if (!transcriptText) {
            this.showToast('No Transcript', 'Record audio or add transcript lines before analyzing.', 'warning');
            return;
        }

        if (!this.isFoundryConfigured) {
            this.showToast(
                'Foundry Not Configured',
                'Open Azure Setup to add your Azure AI Foundry endpoint and key for gpt-6-luna.',
                'warning'
            );
            return;
        }

        this.isAnalyzing = true;
        try {
            const jsonStr = await analyzeCallTranscript({ transcript: transcriptText });
            const analysis = JSON.parse(jsonStr);
            this.applyAnalysisResults(analysis);
            this.showToast('Call Analyzed', 'Case details and 5-parameter assessment populated.', 'success');
        } catch (err) {
            this.showToast('AI Analysis Error', this.extractError(err), 'error');
        } finally {
            this.isAnalyzing = false;
        }
    }

    applyAnalysisResults(analysis) {
        if (analysis.subject) {
            this.caseSubject = analysis.subject;
        }
        if (analysis.caseSummary) {
            this.caseSummary = analysis.caseSummary;
        }

        if (analysis.customerSentiment) {
            this.customerSentimentLabel = analysis.customerSentiment.label || 'Neutral';
            this.customerSentimentScore = analysis.customerSentiment.score;
            this.customerSentimentReason = analysis.customerSentiment.reason || '';
        }
        if (analysis.agentSentiment) {
            this.agentSentimentLabel = analysis.agentSentiment.label || 'Neutral';
            this.agentSentimentScore = analysis.agentSentiment.score;
            this.agentSentimentReason = analysis.agentSentiment.reason || '';
        }

        if (analysis.overallScore !== undefined && analysis.overallScore !== null) {
            this.overallScore = Number(analysis.overallScore).toFixed(1);
        }

        if (Array.isArray(analysis.diarizedTranscript) && analysis.diarizedTranscript.length > 0) {
            this.transcriptEntries = [];
            this.entryCounter = 0;
            analysis.diarizedTranscript.forEach((line) => {
                if (line && line.text) {
                    const spk = line.speaker && line.speaker.toLowerCase().includes('agent') ? 'Agent' : 'Caller';
                    this.appendTranscriptEntry(spk, line.text);
                }
            });
        }

        if (Array.isArray(analysis.parameters) && analysis.parameters.length > 0) {
            this.assessmentParameters = analysis.parameters.slice(0, 5).map((p) => {
                const score = Number(p.score) || 0;
                return {
                    name: p.name,
                    score,
                    scoreDisplay: `${score} / 5`,
                    percent: Math.min(100, Math.max(0, (score / 5) * 100)),
                    feedback: p.feedback || ''
                };
            });
        }
        this.hasAssessment = true;
    }

    handleLoadSampleCall() {
        this.transcriptEntries = [];
        this.entryCounter = 0;
        const sample = [
            { speaker: 'Agent', text: 'Thank you for calling Customer Support, my name is Alex. How can I help you today?' },
            { speaker: 'Caller', text: 'Hi Alex, this is Jordan from Acme Corp. I was double-charged on invoice INV-4092 this morning and need a refund.' },
            { speaker: 'Agent', text: 'I completely understand how frustrating a duplicate charge is, Jordan. Let me pull up invoice INV-4092 right away and verify the transaction.' },
            { speaker: 'Caller', text: 'Thank you, I appreciate the quick help.' },
            { speaker: 'Agent', text: 'I see the duplicate charge of $249.00. I have initiated the refund back to your card, which will settle in 3 to 5 business days, and I am emailing you the confirmation.' }
        ];
        sample.forEach((line) => this.appendTranscriptEntry(line.speaker, line.text));
        if (!this.callerName) {
            this.callerName = 'Jordan';
        }
    }

    appendTranscriptEntry(speaker, text) {
        this.entryCounter += 1;
        const now = new Date();
        const timestamp = now.toTimeString().slice(0, 8);
        const rowClass = speaker === 'Caller' ? 'transcript-bubble caller-bubble' : 'transcript-bubble agent-bubble';

        this.transcriptEntries = [
            ...this.transcriptEntries,
            {
                id: `entry-${this.entryCounter}`,
                speaker,
                text,
                timestamp,
                rowClass
            }
        ];
        this.plainTranscript = this.buildPlainTranscript();
        // Auto-scroll chat window to newest message
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            const win = this.template.querySelector('.transcript-window');
            if (win) {
                win.scrollTop = win.scrollHeight;
            }
        }, 0);
    }

    buildPlainTranscript() {
        return this.transcriptEntries.map((e) => `[${e.timestamp}] ${e.speaker}: ${e.text}`).join('\n');
    }

    // Right Section getters
    get customerSentimentDisplay() {
        return this.customerSentimentScore !== null
            ? `${this.customerSentimentLabel} (${this.customerSentimentScore}%)`
            : this.customerSentimentLabel;
    }
    get agentSentimentDisplay() {
        return this.agentSentimentScore !== null
            ? `${this.agentSentimentLabel} (${this.agentSentimentScore}%)`
            : this.agentSentimentLabel;
    }
    get customerSentimentClass() {
        return this.sentimentBadgeClass(this.customerSentimentLabel);
    }
    get agentSentimentClass() {
        return this.sentimentBadgeClass(this.agentSentimentLabel);
    }

    sentimentBadgeClass(label) {
        const lower = (label || '').toLowerCase();
        if (lower === 'positive') return 'sentiment-badge sentiment-positive';
        if (lower === 'negative') return 'sentiment-badge sentiment-negative';
        return 'sentiment-badge sentiment-neutral';
    }

    // Case Creation
    async handleCreateCase() {
        if (!this.caseSubject || !this.caseSubject.trim()) {
            this.showToast('Missing Subject', 'Please enter or generate a Case Subject.', 'warning');
            return;
        }

        this.isCreatingCase = true;
        try {
            const parsedScore = this.hasAssessment && !Number.isNaN(Number(this.overallScore))
                ? Number(this.overallScore)
                : null;
            const res = await createCaseFromCall({
                subject: this.caseSubject,
                caseSummary: this.caseSummary,
                transcript: this.plainTranscript,
                accountId: this.selectedAccountId,
                contactId: this.selectedContactId,
                callerName: this.callerName,
                customerSentiment: this.customerSentimentDisplay,
                agentSentiment: this.agentSentimentDisplay,
                overallScore: parsedScore,
                assessmentDetails: JSON.stringify(this.assessmentParameters),
                base64Audio: null,
                audioFileName: null
            });
            this.createdCaseId = res.caseId;
            this.createdCaseNumber = res.caseNumber;
            this.showToast('Case Created', `Case ${res.caseNumber} created successfully.`, 'success');
        } catch (err) {
            this.showToast('Case Creation Error', this.extractError(err), 'error');
        } finally {
            this.isCreatingCase = false;
        }
    }

    mergeFloat32Chunks(chunks) {
        let totalLength = 0;
        chunks.forEach((c) => {
            totalLength += c.length;
        });
        const result = new Float32Array(totalLength);
        let offset = 0;
        chunks.forEach((c) => {
            result.set(c, offset);
            offset += c.length;
        });
        return result;
    }

    cleanupAudioResources() {
        if (this.timerInterval) {
            clearInterval(this.timerInterval);
            this.timerInterval = null;
        }
        if (this.segmentInterval) {
            clearInterval(this.segmentInterval);
            this.segmentInterval = null;
        }
        if (this.processorNode) {
            this.processorNode.disconnect();
            this.processorNode = null;
        }
        if (this.sourceNode) {
            this.sourceNode.disconnect();
            this.sourceNode = null;
        }
        if (this.audioContext) {
            this.audioContext.close();
            this.audioContext = null;
        }
        if (this.mediaStream) {
            this.mediaStream.getTracks().forEach((t) => t.stop());
            this.mediaStream = null;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    extractError(err) {
        return err?.body?.message || err?.message || 'An unexpected error occurred.';
    }
}
