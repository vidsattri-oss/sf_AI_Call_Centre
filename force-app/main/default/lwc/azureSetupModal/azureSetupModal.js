import { LightningElement } from 'lwc';
import getConfig from '@salesforce/apex/AzureIntegrationService.getConfig';
import saveConfig from '@salesforce/apex/AzureIntegrationService.saveConfig';
import testAzureConnections from '@salesforce/apex/AzureIntegrationService.testAzureConnections';

export default class AzureSetupModal extends LightningElement {
    speechRegion = '';
    speechEndpoint = '';
    speechApiKey = '';
    speechLanguage = 'en-US';
    foundryEndpoint = '';
    foundryApiKey = '';
    foundryModelName = 'gpt-6-luna';

    isLoading = true;
    isSaving = false;
    statusMessage = '';
    statusIsError = false;

    connectedCallback() {
        this.loadConfig();
    }

    get statusBannerClass() {
        return this.statusIsError
            ? 'slds-notify slds-notify_alert slds-alert_error slds-m-bottom_medium'
            : 'slds-notify slds-notify_alert slds-alert_info slds-m-bottom_medium';
    }

    async loadConfig() {
        this.isLoading = true;
        try {
            const cfg = await getConfig();
            this.speechRegion = cfg.speechRegion || '';
            this.speechEndpoint = cfg.speechEndpoint || '';
            this.speechApiKey = cfg.speechApiKey || '';
            this.speechLanguage = cfg.speechLanguage || 'en-US';
            this.foundryEndpoint = cfg.foundryEndpoint || '';
            this.foundryApiKey = cfg.foundryApiKey || '';
            this.foundryModelName = cfg.foundryModelName || 'gpt-6-luna';
        } catch (err) {
            this.setStatus(this.extractError(err), true);
        } finally {
            this.isLoading = false;
        }
    }

    handleInputChange(event) {
        const field = event.target.dataset.field;
        this[field] = event.target.value;
    }

    async handleSave() {
        this.isSaving = true;
        this.statusMessage = '';
        try {
            const updated = await saveConfig({
                speechRegion: this.speechRegion,
                speechEndpoint: this.speechEndpoint,
                speechApiKey: this.speechApiKey,
                speechLanguage: this.speechLanguage,
                foundryEndpoint: this.foundryEndpoint,
                foundryApiKey: this.foundryApiKey,
                foundryModelName: this.foundryModelName
            });
            this.setStatus('Configuration saved successfully.', false);
            this.dispatchEvent(new CustomEvent('saved', { detail: updated }));
        } catch (err) {
            this.setStatus(this.extractError(err), true);
        } finally {
            this.isSaving = false;
        }
    }

    async handleTestConnections() {
        this.isSaving = true;
        this.statusMessage = '';
        try {
            await saveConfig({
                speechRegion: this.speechRegion,
                speechEndpoint: this.speechEndpoint,
                speechApiKey: this.speechApiKey,
                speechLanguage: this.speechLanguage,
                foundryEndpoint: this.foundryEndpoint,
                foundryApiKey: this.foundryApiKey,
                foundryModelName: this.foundryModelName
            });
            const res = await testAzureConnections();
            const msg = `Speech: ${res.speechMessage} | Foundry: ${res.foundryMessage}`;
            this.setStatus(msg, !(res.speechOk && res.foundryOk));
        } catch (err) {
            this.setStatus(this.extractError(err), true);
        } finally {
            this.isSaving = false;
        }
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    setStatus(msg, isError) {
        this.statusMessage = msg;
        this.statusIsError = isError;
    }

    extractError(err) {
        return err?.body?.message || err?.message || 'Unexpected error occurred.';
    }
}
