public with sharing class CallWorkspaceController {
    public class LookupOption {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String name { get; set; }
        @AuraEnabled public String subtitle { get; set; }
        @AuraEnabled public Id accountId { get; set; }
        @AuraEnabled public String accountName { get; set; }
    }

    public class CaseCreationResult {
        @AuraEnabled public Id caseId { get; set; }
        @AuraEnabled public String caseNumber { get; set; }
        @AuraEnabled public Id contentDocumentId { get; set; }
    }

    @AuraEnabled(cacheable=true)
    public static List<LookupOption> searchAccounts(String searchTerm) {
        String pattern = '%' + (searchTerm != null ? String.escapeSingleQuotes(searchTerm.trim()) : '') + '%';
        List<Account> accounts = [
            SELECT Id, Name, Industry
            FROM Account
            WHERE Name LIKE :pattern
            WITH USER_MODE
            ORDER BY Name ASC
            LIMIT 15
        ];

        List<LookupOption> options = new List<LookupOption>();
        for (Account acc : accounts) {
            LookupOption opt = new LookupOption();
            opt.id = acc.Id;
            opt.name = acc.Name;
            opt.subtitle = acc.Industry;
            options.add(opt);
        }
        return options;
    }

    @AuraEnabled(cacheable=true)
    public static List<LookupOption> searchContacts(String searchTerm, Id accountId) {
        String pattern = '%' + (searchTerm != null ? String.escapeSingleQuotes(searchTerm.trim()) : '') + '%';
        List<Contact> contacts;
        if (accountId != null) {
            contacts = [
                SELECT Id, Name, Email, AccountId, Account.Name
                FROM Contact
                WHERE Name LIKE :pattern AND AccountId = :accountId
                WITH USER_MODE
                ORDER BY Name ASC
                LIMIT 15
            ];
        } else {
            contacts = [
                SELECT Id, Name, Email, AccountId, Account.Name
                FROM Contact
                WHERE Name LIKE :pattern OR Account.Name LIKE :pattern
                WITH USER_MODE
                ORDER BY Name ASC
                LIMIT 15
            ];
        }

        List<LookupOption> options = new List<LookupOption>();
        for (Contact con : contacts) {
            LookupOption opt = new LookupOption();
            opt.id = con.Id;
            opt.name = con.Name;
            opt.subtitle = con.Account != null ? con.Account.Name : con.Email;
            opt.accountId = con.AccountId;
            opt.accountName = con.Account != null ? con.Account.Name : null;
            options.add(opt);
        }
        return options;
    }

    @AuraEnabled
    public static CaseCreationResult createCaseFromCall(
        String subject,
        String caseSummary,
        String transcript,
        Id accountId,
        Id contactId,
        String callerName,
        String customerSentiment,
        String agentSentiment,
        Decimal overallScore,
        String assessmentDetails,
        String base64Audio,
        String audioFileName
    ) {
        if (String.isBlank(subject)) {
            throw new AuraHandledException('Case Subject is required.');
        }

        try {
            String safeSubject = subject.trim();
            if (safeSubject.length() > 255) {
                safeSubject = safeSubject.substring(0, 255);
            }

            Case newCase = new Case(
                Subject = safeSubject,
                Description = caseSummary,
                AccountId = accountId,
                ContactId = contactId,
                Caller_Name__c = callerName,
                Call_Transcript__c = transcript,
                Customer_Sentiment__c = customerSentiment,
                Agent_Sentiment__c = agentSentiment,
                Call_Assessment_Score__c = overallScore,
                Call_Assessment_Details__c = assessmentDetails,
                Origin = 'Phone',
                Status = 'New'
            );

            insert as user newCase;

            Case insertedCase = [SELECT Id, CaseNumber FROM Case WHERE Id = :newCase.Id WITH USER_MODE LIMIT 1];
            CaseCreationResult res = new CaseCreationResult();
            res.caseId = insertedCase.Id;
            res.caseNumber = insertedCase.CaseNumber;

            if (String.isNotBlank(base64Audio)) {
                res.contentDocumentId = attachRecordingInternal(
                    insertedCase.Id,
                    base64Audio,
                    String.isNotBlank(audioFileName) ? audioFileName : 'Call_Recording_' + insertedCase.CaseNumber + '.wav'
                );
            }

            return res;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static Id attachCallRecording(Id caseId, String base64Audio, String audioFileName) {
        if (caseId == null || String.isBlank(base64Audio)) {
            return null;
        }
        try {
            String fileName = String.isNotBlank(audioFileName) ? audioFileName : 'Call_Recording.wav';
            return attachRecordingInternal(caseId, base64Audio, fileName);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    private static Id attachRecordingInternal(Id caseId, String base64Audio, String fileName) {
        ContentVersion cv = new ContentVersion(
            Title = fileName,
            PathOnClient = fileName,
            VersionData = EncodingUtil.base64Decode(base64Audio),
            FirstPublishLocationId = caseId
        );
        insert as user cv;
        ContentVersion insertedCv = [
            SELECT ContentDocumentId
            FROM ContentVersion
            WHERE Id = :cv.Id
            WITH USER_MODE
            LIMIT 1
        ];
        return insertedCv.ContentDocumentId;
    }
}
