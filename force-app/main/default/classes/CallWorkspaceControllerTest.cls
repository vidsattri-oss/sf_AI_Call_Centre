@IsTest
private class CallWorkspaceControllerTest {
    private class AzureMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            String endpoint = req.getEndpoint();

            if (endpoint.contains('issueToken')) {
                res.setBody('mock-token');
            } else if (endpoint.contains('stt.speech.microsoft.com')) {
                res.setBody('{"RecognitionStatus":"Success","DisplayText":"Hello, I need help with my billing invoice."}');
            } else {
                String aiContent = JSON.serialize(new Map<String, Object>{
                    'subject' => 'Billing Invoice Inquiry',
                    'caseSummary' => 'Caller requested clarification on recent billing invoice.',
                    'customerSentiment' => new Map<String, Object>{ 'label' => 'Neutral', 'score' => 65, 'reason' => 'Polite inquiry.' },
                    'agentSentiment' => new Map<String, Object>{ 'label' => 'Positive', 'score' => 92, 'reason' => 'Helpful tone.' },
                    'overallScore' => 4.6,
                    'parameters' => new List<Object>{
                        new Map<String, Object>{ 'name' => 'Greeting & Opening', 'score' => 5, 'feedback' => 'Clear greeting.' },
                        new Map<String, Object>{ 'name' => 'Active Listening & Empathy', 'score' => 5, 'feedback' => 'Attentive.' },
                        new Map<String, Object>{ 'name' => 'Problem Understanding & Accuracy', 'score' => 4, 'feedback' => 'Accurate.' },
                        new Map<String, Object>{ 'name' => 'Resolution & Next Steps', 'score' => 5, 'feedback' => 'Resolved.' },
                        new Map<String, Object>{ 'name' => 'Communication Clarity & Tone', 'score' => 4, 'feedback' => 'Clear.' }
                    }
                });
                if (endpoint.contains('/responses')) {
                    res.setBody(JSON.serialize(new Map<String, Object>{
                        'output' => new List<Object>{
                            new Map<String, Object>{
                                'type' => 'message',
                                'content' => new List<Object>{
                                    new Map<String, Object>{ 'type' => 'output_text', 'text' => aiContent }
                                }
                            }
                        }
                    }));
                } else {
                    res.setBody(JSON.serialize(new Map<String, Object>{
                        'choices' => new List<Object>{
                            new Map<String, Object>{
                                'message' => new Map<String, Object>{ 'content' => aiContent }
                            }
                        }
                    }));
                }
            }
            return res;
        }
    }

    @IsTest
    static void testConfigAndAzureCallouts() {
        AzureIntegrationService.AzureConfigDTO saved = AzureIntegrationService.saveConfig(
            'eastus',
            null,
            'speech-secret-key',
            'en-US',
            'https://omniharness-foundry-us-8e1fd2.services.ai.azure.com/openai/v1',
            'foundry-secret-key',
            'gpt-6-luna'
        );
        System.assertEquals(true, saved.isSpeechConfigured);
        System.assertEquals(true, saved.isFoundryConfigured);
        System.assertEquals('********', saved.speechApiKey);

        Test.setMock(HttpCalloutMock.class, new AzureMock());
        Test.startTest();
        AzureIntegrationService.TranscriptionResult stt = AzureIntegrationService.transcribeAudio(
            EncodingUtil.base64Encode(Blob.valueOf('fake-wav-bytes')),
            'audio/wav'
        );
        String analysisJson = AzureIntegrationService.analyzeCallTranscript('Caller: Hello\nAgent: Hi, how can I help?');
        AzureIntegrationService.ConnectionTestResult conn = AzureIntegrationService.testAzureConnections();
        Test.stopTest();

        System.assertEquals('Success', stt.status);
        System.assert(stt.recognizedText.contains('billing invoice'));
        System.assert(analysisJson.contains('Billing Invoice Inquiry'));
        System.assertEquals(true, conn.speechOk);
        System.assertEquals(true, conn.foundryOk);
    }

    @IsTest
    static void testSearchAndCaseCreation() {
        Account acc = new Account(Name = 'Acme Corp', Industry = 'Technology');
        insert acc;
        Contact con = new Contact(FirstName = 'Jane', LastName = 'Doe', AccountId = acc.Id, Email = 'jane@acme.com');
        insert con;

        Test.startTest();
        List<CallWorkspaceController.LookupOption> accs = CallWorkspaceController.searchAccounts('Acme');
        List<CallWorkspaceController.LookupOption> cons = CallWorkspaceController.searchContacts('Jane', acc.Id);
        CallWorkspaceController.CaseCreationResult res = CallWorkspaceController.createCaseFromCall(
            'Billing Inquiry',
            'Customer asked about invoice #123.',
            'Caller: Hi\nAgent: Hello',
            acc.Id,
            con.Id,
            'Jane Doe',
            'Neutral (65%)',
            'Positive (92%)',
            4.6,
            '[{"name":"Greeting & Opening","score":5}]',
            EncodingUtil.base64Encode(Blob.valueOf('audio-data')),
            'test_call.wav'
        );
        Test.stopTest();

        System.assertEquals(1, accs.size());
        System.assertEquals(1, cons.size());
        System.assertNotEquals(null, res.caseId);
        System.assertNotEquals(null, res.contentDocumentId);
    }
}
