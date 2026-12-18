<?php
declare(strict_types=1);
const DIAGNOSTIC_INTERVAL = 120;
require_once 'vendor/autoload.php';

// Require headers.php from /src directory
$headers = include dirname(__DIR__) . '/src/headers.php';

use Bcgov\NaadConnector\LoggerFactory;
use Bcgov\NaadConnector\Database;
use Bcgov\NaadConnector\DestinationClient;
use Bcgov\NaadConnector\NaadRepositoryClient;
use Bcgov\NaadConnector\Config\ApplicationConfig;
use Bcgov\NaadConnector\Config\DatabaseConfig;
use Bcgov\NaadConnector\Config\LoggerConfig;

use GuzzleHttp\Client;

// Get environment variables for configuring a socket connection.
$dbConfig = new DatabaseConfig();
$appConfig = new ApplicationConfig();
$logConfig = new LoggerConfig(sprintf("socket-%s", $appConfig->getFeedId()));


// Create loggers for each component.
$logger = LoggerFactory::createLogger(
    $logConfig->getLogPath(),
    $logConfig->getLogRetentionDays(),
    $logConfig->getLogLevel()
);

$naadSocketConnectionLogger = $logger->withName('NaadSocketConnection');
$destinationClientLogger    = $logger->withName('DestinationClient');
$naadSocketClientLogger     = $logger->withName('NaadSocketClient');
$databaseLogger             = $logger->withName('Database');
$repositoryClientLogger     = $logger->withName('NaadRepositoryClient');


// Get environment variables for configuring a socket connection.
$dbConfig = new DatabaseConfig();
$appConfig = new ApplicationConfig();


// Create a new Database instance.
$database = new Database($databaseLogger, $dbConfig);

// Create a new Guzzle Client.
$guzzleClient = new Client();

// configure the guzzle client for the DestinationClient
$destinationGuzzleclient = new Client(
    [
    'base_uri' => $appConfig->getDestinationUrl(),
    'auth'     => [
        $appConfig->getDestinationUser(),
        $appConfig->getDestinationPassword()
    ],
    'headers'  => $headers // secure headers for api requests
    ]
);


// Create a new DestinationClient instance with the provided configuration.
$destinationClient = new DestinationClient(
    $destinationClientLogger,
    $database,
    $destinationGuzzleclient,
);

// Create a new RepositoryClient instance with the provided configuration.
$repositoryClient = new NaadRepositoryClient(
    $guzzleClient,
    $appConfig->getNaadRepoUrl(),
    $repositoryClientLogger
);
//phpcs:ignore PEAR.ControlStructures.ControlSignature.Found
while (true){
    $logger->debug(
        'Diagnostic: ', [
        "DB USER"  => $dbConfig->getDatabaseServiceUser(),
        "APP USER" => $appConfig->getDestinationUser(),
        "APP URL"  => $appConfig->getDestinationUrl()
        ]
    );

    $destinationClient->sendAlerts();
    sleep(DIAGNOSTIC_INTERVAL);

}
