package tw.edu.fcu.campus.safety;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.servlet.HandlerInterceptor;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Current;

import java.util.ArrayList;
import java.util.List;

/**
 * 每個帶登入憑證的 API 請求：帳號已停權回 403 ACCOUNT_SUSPENDED，已刪除回 401（FR-24）。
 * 不用登入的路徑（登入、註冊、驗證信箱、說明文字、健康檢查）不檢查；登入本身另外在密碼正確之後才擋，不透露停權給不知道密碼的人。
 */
@Configuration
public class AccountGuard implements HandlerInterceptor, WebMvcConfigurer {
    private final AccountStatus status;
    private final String contact;

    public AccountGuard(AccountStatus status, @Value("${app.contact-email:jackiepeng2023@outlook.com}") String contact) {
        this.status = status; this.contact = contact;
    }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(this).addPathPatterns("/api/**").excludePathPatterns("/api/v1/auth/**", "/api/v1/meta/**", "/api/v1/health");
    }

    @Override
    public boolean preHandle(HttpServletRequest req, HttpServletResponse res, Object handler) {
        var a = SecurityContextHolder.getContext().getAuthentication();
        if (a == null || !(a.getPrincipal() instanceof Current.Principal p)) return true;
        check(p.id());
        return true;
    }

    /** 停權或已刪除時丟出錯誤；WebSocket 連線與登入也用它 */
    public void check(int uid) {
        var st = status.of(uid);
        if (st.gone()) throw new ApiException(401, "UNAUTHORIZED", "登入已失效，請重新登入");
        if (st.suspended()) throw suspended(st.reason());
    }

    public ApiException suspended(String reason) { return suspended(reason, contact); }

    static ApiException suspended(String reason, String contact) {
        List<String> why = new ArrayList<>();
        if (reason != null && !reason.isBlank()) why.add("原因：" + reason.strip());
        why.add("如有疑問，請寫信到 " + contact);
        return new ApiException(403, "ACCOUNT_SUSPENDED", "這個帳號已經停權，暫時不能使用", why);
    }

    public String contact() { return contact; }
}
