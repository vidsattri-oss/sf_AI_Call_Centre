public with sharing class AzureIntegrationService {
    private static final String MASKED_KEY = '********';
    private static final String DEFAULT_FOUNDRY_ENDPOINT = 'https://omniharness-foundry-us-8e1fd2.services.ai.azure.com/openai/v1';

    public class AzureConfigDTO {
        @AuraEnabled public String speechRegion { get; set; }
        @AuraEnabled public String speechEndpoint { get; set; }
        @AuraEnabled public String speechApiKey { get; set; }
        @AuraEnabled public String speechLanguage { get; set; }
        @AuraEnabled public String foundryEndpoint { get; set; }
        @AuraEnabled public String foundryApiKey { get; set; }
        @AuraEnabled public String foundryModelName { get; set; }
        @AuraEnabled public Boolean isSpeechConfigured { get; set; }
        @AuraEnabled public Boolean isFoundryConfigured { get; set; }
    }

    public class TranscriptionResult {
        @AuraEnabled public String recognizedText { get; set; }
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public String errorMessage { get; set; }
    }

    public class ConnectionTestResult {
        @AuraEnabled public Boolean speechOk { get; set; }
        @AuraEnabled public String speechMessage { get; set; }
        @AuraEnabled public Boolean foundryOk { get; set; }
        @AuraEnabled public String foundryMessage { get; set; }
    }

    @AuraEnabled
    public static AzureConfigDTO getConfig() {
        Azure_Call_Assistant_Config__c cfg = Azure_Call_Assistant_Config__c.getOrgDefaults();
        AzureConfigDTO dto = new AzureConfigDTO();
        dto.speechRegion = cfg.Speech_Region__c;
        dto.speechEndpoint = cfg.Speech_Endpoint__c;
        dto.speechApiKey = String.isNotBlank(cfg.Speech_API_Key__c) ? MASKED_KEY : '';
        dto.speechLanguage = String.isNotBlank(cfg.Speech_Language__c) ? cfg.Speech_Language__c : 'en-US';
        dto.foundryEndpoint = String.isNotBlank(cfg.Foundry_Endpoint__c) ? cfg.Foundry_Endpoint__c : DEFAULT_FOUNDRY_ENDPOINT;
        dto.foundryApiKey = String.isNotBlank(cfg.Foundry_API_Key__c) ? MASKED_KEY : '';
        dto.foundryModelName = String.isNotBlank(cfg.Foundry_Model_Name__c) ? cfg.Foundry_Model_Name__c : 'gpt-6-luna';
        dto.isSpeechConfigured = String.isNotBlank(cfg.Speech_API_Key__c) &&
            (String.isNotBlank(cfg.Speech_Region__c) || String.isNotBlank(cfg.Speech_Endpoint__c));
        dto.isFoundryConfigured = String.isNotBlank(cfg.Foundry_Endpoint__c) && String.isNotBlank(cfg.Foundry_API_Key__c);
        return dto;
    }

    @AuraEnabled
    public static AzureConfigDTO saveConfig(
        String speechRegion,
        String speechEndpoint,
        String speechApiKey,
        String speechLanguage,
        String foundryEndpoint,
        String foundryApiKey,
        String foundryModelName
    ) {
        Azure_Call_Assistant_Config__c cfg = Azure_Call_Assistant_Config__c.getOrgDefaults();
        if (cfg.Id == null) {
            cfg = new Azure_Call_Assistant_Config__c(SetupOwnerId = UserInfo.getOrganizationId());
        }

        cfg.Speech_Region__c = speechRegion != null ? speechRegion.trim() : null;
        cfg.Speech_Endpoint__c = speechEndpoint != null ? speechEndpoint.trim() : null;
        if (String.isNotBlank(speechApiKey) && speechApiKey.trim() != MASKED_KEY) {
            cfg.Speech_API_Key__c = speechApiKey.trim();
        }
        cfg.Speech_Language__c = String.isNotBlank(speechLanguage) ? speechLanguage.trim() : 'en-US';

        cfg.Foundry_Endpoint__c = foundryEndpoint != null ? foundryEndpoint.trim() : null;
        if (String.isNotBlank(foundryApiKey) && foundryApiKey.trim() != MASKED_KEY) {
            cfg.Foundry_API_Key__c = foundryApiKey.trim();
        }
        cfg.Foundry_Model_Name__c = String.isNotBlank(foundryModelName) ? foundryModelName.trim() : 'gpt-6-luna';

        upsert cfg;
        return getConfig();
    }

    @AuraEnabled
    public static TranscriptionResult transcribeAudio(String base64Audio, String contentType) {
        TranscriptionResult result = new TranscriptionResult();
        if (String.isBlank(base64Audio)) {
            result.status = 'Error';
            result.errorMessage = 'Audio payload is empty.';
            return result;
        }

        Azure_Call_Assistant_Config__c cfg = Azure_Call_Assistant_Config__c.getOrgDefaults();
        if (String.isBlank(cfg.Speech_API_Key__c) ||
            (String.isBlank(cfg.Speech_Region__c) && String.isBlank(cfg.Speech_Endpoint__c))) {
            throw new AuraHandledException('Azure Speech Service is not configured. Open Azure Setup to add your Region/Endpoint and API Key.');
        }

        String lang = String.isNotBlank(cfg.Speech_Language__c) ? cfg.Speech_Language__c : 'en-US';
        String endpoint = buildSpeechEndpoint(cfg, lang);

        HttpRequest req = new HttpRequest();
        req.setEndpoint(endpoint);
        req.setMethod('POST');
        req.setTimeout(60000);
        req.setHeader('Ocp-Apim-Subscription-Key', cfg.Speech_API_Key__c);
        req.setHeader('Accept', 'application/json');
        req.setHeader(
            'Content-Type',
            String.isNotBlank(contentType) ? contentType : 'audio/wav; codecs=audio/pcm; samplerate=16000'
        );
        req.setBodyAsBlob(EncodingUtil.base64Decode(base64Audio));

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
            if (String.isBlank(res.getBody())) {
                result.status = 'NoMatch';
                result.recognizedText = '';
                return result;
            }
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            result.status = (String) parsed.get('RecognitionStatus');
            result.recognizedText = (String) parsed.get('DisplayText');
            if (String.isBlank(result.recognizedText) && parsed.containsKey('NBest')) {
                List<Object> nbest = (List<Object>) parsed.get('NBest');
                if (!nbest.isEmpty()) {
                    Map<String, Object> top = (Map<String, Object>) nbest[0];
                    result.recognizedText = (String) top.get('Display');
                }
            }
            return result;
        }

        throw new AuraHandledException('Azure Speech error (' + res.getStatusCode() + '): ' + res.getBody());
    }

    @AuraEnabled
    public static String classifyLiveSpeaker(String recentHistory, String latestText) {
        if (String.isBlank(latestText)) {
            return 'Caller';
        }
        Azure_Call_Assistant_Config__c cfg = Azure_Call_Assistant_Config__c.getOrgDefaults();
        if (String.isBlank(cfg.Foundry_API_Key__c)) {
            return heuristicSpeaker(recentHistory, latestText);
        }

        try {
            String rawEndpoint = String.isNotBlank(cfg.Foundry_Endpoint__c) ? cfg.Foundry_Endpoint__c.trim() : DEFAULT_FOUNDRY_ENDPOINT;
            String modelName = String.isNotBlank(cfg.Foundry_Model_Name__c) ? cfg.Foundry_Model_Name__c : 'gpt-6-luna';
            Boolean useResponsesApi = isResponsesEndpoint(rawEndpoint);
            String targetEndpoint = normalizeFoundryEndpoint(rawEndpoint, useResponsesApi);

            String prompt =
                'You are classifying a live customer support call line as either "Caller" (customer) or "Agent" (support rep). ' +
                'Reply with ONLY one word: Caller or Agent.\n\n' +
                'Recent transcript:\n' + (String.isNotBlank(recentHistory) ? recentHistory : '(start of call)') + '\n\n' +
                'Latest line: ' + latestText;

            Map<String, Object> payload = useResponsesApi
                ? new Map<String, Object>{
                    'model' => modelName,
                    'input' => prompt
                }
                : new Map<String, Object>{
                    'model' => modelName,
                    'messages' => new List<Object>{
                        new Map<String, Object>{ 'role' => 'user', 'content' => prompt }
                    }
                };

            HttpRequest req = new HttpRequest();
            req.setEndpoint(targetEndpoint);
            req.setMethod('POST');
            req.setTimeout(10000);
            req.setHeader('Content-Type', 'application/json');
            req.setHeader('api-key', cfg.Foundry_API_Key__c);
            req.setHeader('Authorization', 'Bearer ' + cfg.Foundry_API_Key__c);
            req.setBody(JSON.serialize(payload));

            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
                String content = extractFoundryContent(res.getBody(), useResponsesApi);
                if (String.isNotBlank(content) && content.toLowerCase().contains('agent')) {
                    return 'Agent';
                }
                if (String.isNotBlank(content) && content.toLowerCase().contains('caller')) {
                    return 'Caller';
                }
            }
        } catch (Exception e) {
            // Fall back to heuristic on timeout/error
        }
        return heuristicSpeaker(recentHistory, latestText);
    }

    private static String heuristicSpeaker(String recentHistory, String latestText) {
        String lower = latestText.toLowerCase();
        if (lower.contains('thank you for calling') || lower.contains('how can i help') || lower.contains('my name is')) {
            return 'Agent';
        }
        if (String.isBlank(recentHistory)) {
            return 'Caller';
        }
        List<String> lines = recentHistory.split('\n');
        String lastLine = lines[lines.size() - 1];
        return lastLine.contains('Agent:') ? 'Caller' : 'Agent';
    }

    @AuraEnabled
    public static String analyzeCallTranscript(String transcript) {
        if (String.isBlank(transcript)) {
            throw new AuraHandledException('Transcript cannot be empty for AI analysis.');
        }

        Azure_Call_Assistant_Config__c cfg = Azure_Call_Assistant_Config__c.getOrgDefaults();
        if (String.isBlank(cfg.Foundry_Endpoint__c) || String.isBlank(cfg.Foundry_API_Key__c)) {
            throw new AuraHandledException('Azure AI Foundry is not configured. Open Azure Setup to add your Endpoint and API Key.');
        }

        String rawEndpoint = String.isNotBlank(cfg.Foundry_Endpoint__c) ? cfg.Foundry_Endpoint__c.trim() : DEFAULT_FOUNDRY_ENDPOINT;
        String modelName = String.isNotBlank(cfg.Foundry_Model_Name__c) ? cfg.Foundry_Model_Name__c : 'gpt-6-luna';
        Boolean useResponsesApi = isResponsesEndpoint(rawEndpoint);
        String targetEndpoint = normalizeFoundryEndpoint(rawEndpoint, useResponsesApi);

        String systemPrompt =
            'You are an expert Salesforce Service Cloud Call Quality & Case Summarization AI. ' +
            'Analyze the provided call transcript between a Caller and an Agent. ' +
            'Return ONLY valid JSON (no markdown fences) with this exact structure:\n' +
            '{\n' +
            '  "subject": "Concise Salesforce Case Subject (max 80 chars)",\n' +
            '  "caseSummary": "Clear 2-4 sentence summary of the customer issue, key details, and resolution/next steps.",\n' +
            '  "customerSentiment": { "label": "Positive|Neutral|Negative", "score": 0, "reason": "1 sentence explanation" },\n' +
            '  "agentSentiment": { "label": "Positive|Neutral|Negative", "score": 0, "reason": "1 sentence explanation" },\n' +
            '  "overallScore": 4.2,\n' +
            '  "diarizedTranscript": [\n' +
            '    { "speaker": "Agent|Caller", "text": "Spoken line" }\n' +
            '  ],\n' +
            '  "parameters": [\n' +
            '    { "name": "Greeting & Opening", "score": 4, "feedback": "Brief coaching note" },\n' +
            '    { "name": "Active Listening & Empathy", "score": 4, "feedback": "Brief coaching note" },\n' +
            '    { "name": "Problem Understanding & Accuracy", "score": 4, "feedback": "Brief coaching note" },\n' +
            '    { "name": "Resolution & Next Steps", "score": 4, "feedback": "Brief coaching note" },\n' +
            '    { "name": "Communication Clarity & Tone", "score": 4, "feedback": "Brief coaching note" }\n' +
            '  ]\n' +
            '}\n' +
            'Scores for sentiment are 0-100; scores for each parameter and overallScore are 1-5.';

        Map<String, Object> payload;
        if (useResponsesApi) {
            payload = new Map<String, Object>{
                'model' => modelName,
                'input' => systemPrompt + '\n\nCall Transcript:\n' + transcript
            };
        } else {
            payload = new Map<String, Object>{
                'model' => modelName,
                'response_format' => new Map<String, Object>{ 'type' => 'json_object' },
                'messages' => new List<Object>{
                    new Map<String, Object>{ 'role' => 'system', 'content' => systemPrompt },
                    new Map<String, Object>{ 'role' => 'user', 'content' => 'Call Transcript:\n' + transcript }
                }
            };
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint(targetEndpoint);
        req.setMethod('POST');
        req.setTimeout(60000);
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('api-key', cfg.Foundry_API_Key__c);
        req.setHeader('Authorization', 'Bearer ' + cfg.Foundry_API_Key__c);
        req.setBody(JSON.serialize(payload));

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
            String content = extractFoundryContent(res.getBody(), useResponsesApi);
            if (String.isNotBlank(content)) {
                return stripCodeFences(content);
            }
            throw new AuraHandledException('Azure Foundry returned an empty response: ' + res.getBody());
        }

        throw new AuraHandledException('Azure Foundry error (' + res.getStatusCode() + '): ' + res.getBody());
    }

    @AuraEnabled
    public static ConnectionTestResult testAzureConnections() {
        Azure_Call_Assistant_Config__c cfg = Azure_Call_Assistant_Config__c.getOrgDefaults();
        ConnectionTestResult resDto = new ConnectionTestResult();

        if (String.isBlank(cfg.Speech_API_Key__c) ||
            (String.isBlank(cfg.Speech_Region__c) && String.isBlank(cfg.Speech_Endpoint__c))) {
            resDto.speechOk = false;
            resDto.speechMessage = 'Missing Speech Region/Endpoint or API Key.';
        } else {
            try {
                String tokenUrl = String.isNotBlank(cfg.Speech_Region__c)
                    ? 'https://' + cfg.Speech_Region__c.trim() + '.api.cognitive.microsoft.com/sts/v1.0/issueToken'
                    : buildSpeechEndpoint(cfg, 'en-US');
                HttpRequest req = new HttpRequest();
                req.setEndpoint(tokenUrl);
                req.setMethod('POST');
                req.setTimeout(15000);
                req.setHeader('Ocp-Apim-Subscription-Key', cfg.Speech_API_Key__c);
                req.setHeader('Content-Length', '0');
                HttpResponse res = new Http().send(req);
                resDto.speechOk = (res.getStatusCode() >= 200 && res.getStatusCode() < 300);
                resDto.speechMessage = resDto.speechOk
                    ? 'Connected to Azure Speech (' + res.getStatusCode() + ').'
                    : 'HTTP ' + res.getStatusCode() + ': ' + res.getStatus();
            } catch (Exception e) {
                resDto.speechOk = false;
                resDto.speechMessage = e.getMessage();
            }
        }

        if (String.isBlank(cfg.Foundry_Endpoint__c) || String.isBlank(cfg.Foundry_API_Key__c)) {
            resDto.foundryOk = false;
            resDto.foundryMessage = 'Missing Foundry Endpoint or API Key.';
        } else {
            try {
                String rawEndpoint = cfg.Foundry_Endpoint__c.trim();
                String modelName = String.isNotBlank(cfg.Foundry_Model_Name__c) ? cfg.Foundry_Model_Name__c : 'gpt-6-luna';
                Boolean useResponsesApi = isResponsesEndpoint(rawEndpoint);
                String targetEndpoint = normalizeFoundryEndpoint(rawEndpoint, useResponsesApi);

                Map<String, Object> payload = useResponsesApi
                    ? new Map<String, Object>{
                        'model' => modelName,
                        'input' => 'Reply OK'
                    }
                    : new Map<String, Object>{
                        'model' => modelName,
                        'max_tokens' => 10,
                        'messages' => new List<Object>{
                            new Map<String, Object>{ 'role' => 'user', 'content' => 'Reply OK' }
                        }
                    };
                HttpRequest req = new HttpRequest();
                req.setEndpoint(targetEndpoint);
                req.setMethod('POST');
                req.setTimeout(20000);
                req.setHeader('Content-Type', 'application/json');
                req.setHeader('api-key', cfg.Foundry_API_Key__c);
                req.setHeader('Authorization', 'Bearer ' + cfg.Foundry_API_Key__c);
                req.setBody(JSON.serialize(payload));
                HttpResponse res = new Http().send(req);
                resDto.foundryOk = (res.getStatusCode() >= 200 && res.getStatusCode() < 300);
                resDto.foundryMessage = resDto.foundryOk
                    ? 'Connected to Azure Foundry ' + modelName + ' (' + res.getStatusCode() + ').'
                    : 'HTTP ' + res.getStatusCode() + ': ' + res.getBody();
            } catch (Exception e) {
                resDto.foundryOk = false;
                resDto.foundryMessage = e.getMessage();
            }
        }

        return resDto;
    }

    private static String buildSpeechEndpoint(Azure_Call_Assistant_Config__c cfg, String lang) {
        if (String.isNotBlank(cfg.Speech_Endpoint__c)) {
            String base = cfg.Speech_Endpoint__c.trim();
            // Azure Portal Overview shows https://<region>.api.cognitive.microsoft.com/,
            // whereas the STT REST API host is https://<region>.stt.speech.microsoft.com
            if (base.toLowerCase().contains('.api.cognitive.microsoft.com')) {
                String region = String.isNotBlank(cfg.Speech_Region__c)
                    ? cfg.Speech_Region__c.trim()
                    : base.substringBetween('https://', '.api.cognitive.microsoft.com');
                if (String.isNotBlank(region)) {
                    return 'https://' + region +
                        '.stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1?language=' +
                        EncodingUtil.urlEncode(lang, 'UTF-8') + '&format=detailed';
                }
            }
            if (base.endsWith('/')) {
                base = base.substring(0, base.length() - 1);
            }
            if (!base.toLowerCase().contains('/speech/recognition')) {
                base += '/speech/recognition/conversation/cognitiveservices/v1';
            }
            if (base.contains('language=')) {
                return base;
            }
            String sep = base.contains('?') ? '&' : '?';
            return base + sep + 'language=' + EncodingUtil.urlEncode(lang, 'UTF-8') + '&format=detailed';
        }
        return 'https://' + cfg.Speech_Region__c.trim() +
            '.stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1?language=' +
            EncodingUtil.urlEncode(lang, 'UTF-8') + '&format=detailed';
    }

    private static Boolean isResponsesEndpoint(String endpoint) {
        String lower = endpoint.toLowerCase();
        return lower.contains('/responses') || !lower.contains('/chat/completions');
    }

    private static String normalizeFoundryEndpoint(String endpoint, Boolean useResponsesApi) {
        String clean = endpoint.endsWith('/') ? endpoint.substring(0, endpoint.length() - 1) : endpoint;
        if (useResponsesApi && !clean.toLowerCase().contains('/responses')) {
            return clean + '/responses';
        }
        return clean;
    }

    private static String extractFoundryContent(String responseBody, Boolean useResponsesApi) {
        Map<String, Object> bodyMap = (Map<String, Object>) JSON.deserializeUntyped(responseBody);
        if (useResponsesApi) {
            if (bodyMap.containsKey('output_text') && bodyMap.get('output_text') != null) {
                return String.valueOf(bodyMap.get('output_text'));
            }
            List<Object> outputList = (List<Object>) bodyMap.get('output');
            if (outputList != null) {
                for (Object itemObj : outputList) {
                    Map<String, Object> item = (Map<String, Object>) itemObj;
                    List<Object> contentList = (List<Object>) item.get('content');
                    if (contentList != null) {
                        for (Object cObj : contentList) {
                            Map<String, Object> cMap = (Map<String, Object>) cObj;
                            if (cMap.containsKey('text') && cMap.get('text') != null) {
                                return String.valueOf(cMap.get('text'));
                            }
                        }
                    }
                }
            }
            return null;
        }
        List<Object> choices = (List<Object>) bodyMap.get('choices');
        if (choices != null && !choices.isEmpty()) {
            Map<String, Object> firstChoice = (Map<String, Object>) choices[0];
            Map<String, Object> message = (Map<String, Object>) firstChoice.get('message');
            return (String) message.get('content');
        }
        return null;
    }

    private static String stripCodeFences(String raw) {
        if (String.isBlank(raw)) {
            return raw;
        }
        String trimmed = raw.trim();
        if (trimmed.startsWith('```')) {
            Integer firstNewline = trimmed.indexOf('\n');
            if (firstNewline > -1) {
                trimmed = trimmed.substring(firstNewline + 1);
            }
            if (trimmed.endsWith('```')) {
                trimmed = trimmed.substring(0, trimmed.length() - 3);
            }
        }
        return trimmed.trim();
    }
}
