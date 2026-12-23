package tw.edu.fcu.campus.bdd;

import org.junit.platform.suite.api.ConfigurationParameter;
import org.junit.platform.suite.api.IncludeEngines;
import org.junit.platform.suite.api.SelectClasspathResource;
import org.junit.platform.suite.api.Suite;

import static io.cucumber.junit.platform.engine.Constants.GLUE_PROPERTY_NAME;
import static io.cucumber.junit.platform.engine.Constants.PLUGIN_PROPERTY_NAME;

/** 推薦規則的 Cucumber 情境：直接呼叫排序引擎，不用資料庫，跟著單元測試一起跑 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/ranking")
@ConfigurationParameter(key = GLUE_PROPERTY_NAME, value = "tw.edu.fcu.campus.bdd.ranking")
@ConfigurationParameter(key = PLUGIN_PROPERTY_NAME, value = "html:target/cucumber/ranking.html, json:target/cucumber/ranking.json")
public class RankingFeaturesTest {}
