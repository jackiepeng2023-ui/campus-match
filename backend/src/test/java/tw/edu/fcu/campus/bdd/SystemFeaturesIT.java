package tw.edu.fcu.campus.bdd;

import org.junit.platform.suite.api.ConfigurationParameter;
import org.junit.platform.suite.api.IncludeEngines;
import org.junit.platform.suite.api.SelectClasspathResource;
import org.junit.platform.suite.api.Suite;

import static io.cucumber.junit.platform.engine.Constants.GLUE_PROPERTY_NAME;
import static io.cucumber.junit.platform.engine.Constants.PLUGIN_PROPERTY_NAME;

/**
 * 組隊主線的 Cucumber 情境：對執行中的後端呼叫 API（Demo 模式，會重置示範資料）。名稱是 IT 結尾，平常的 ./mvnw test 不會跑到。
 * 執行：SQA_BASE_URL=http://localhost:8080 APP_DEMO_PASSWORD=… ./mvnw test -Dtest=SystemFeaturesIT
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/system")
@ConfigurationParameter(key = GLUE_PROPERTY_NAME, value = "tw.edu.fcu.campus.bdd.system")
@ConfigurationParameter(key = PLUGIN_PROPERTY_NAME, value = "html:target/cucumber/system.html, json:target/cucumber/system.json")
public class SystemFeaturesIT {}
