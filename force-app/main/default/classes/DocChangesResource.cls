/**
 * Thin REST entry point for the docs change ingest. All logic lives in DocChangeIngestService.
 * POST /services/apexrest/docchanges/
 */
@RestResource(urlMapping='/docchanges/*')
global with sharing class DocChangesResource {

    @HttpPost
    global static void doPost() {
        DocChangeIngestService.Result result;
        if (!FeatureManagement.checkPermission('Docs_Ingest_Api')) {
            result = DocChangeIngestService.error(403, 'Missing custom permission Docs_Ingest_Api.');
        } else {
            String body = null;
            try {
                Blob raw = RestContext.request.requestBody;
                body = raw == null ? null : raw.toString();
            } catch (Exception e) {
                body = null;
            }
            result = new DocChangeIngestService().ingest(body);
        }
        System.debug(LoggingLevel.INFO, 'docchanges key=' + result.key + ' status=' + result.statusCode);
        RestContext.response.statusCode = result.statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(result.body));
    }
}
